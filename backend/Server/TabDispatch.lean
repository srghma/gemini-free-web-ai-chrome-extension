module

public import AiResponseParser
public import Common.CommandExec
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.RunTurnCommands.In
public import ApiTypes.Frontend.CancelTask.In
public import ApiTypes.Frontend.CancelTask.Out
public import Server.State
public import Server.Queue
public import Server.PromptQueue

@[expose] public section

namespace Server

open AiResponseParser
open AiResponseParser.KnownCodeLanguages
open NonEmpty.StringSlice
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.RunTurnCommands
open ApiTypes.Frontend.CancelTask

def suffix6 (s : String) : String :=
  if s.length <= 6 then s else (s.toSlice.takeEnd 6).copy

def mergeTabTurns (session : TabState) (incoming : Array ExtractedTurn) : TabState :=
  let edited := session.editedTurnIds
  let merged := incoming.map fun t =>
    if edited.contains t.id then
      match session.turns.find? (·.id == t.id) with
      | some existing => existing
      | none => t
    else t
  { session with turns := merged }

def editTabTurn (rt : RuntimeState) (tabId turnId chatContent : String) : IO Bool := do
  let some t ← rt.getTab? tabId | return false
  if !t.turns.any (·.id == turnId) then return false
  discard <| rt.modifyTab tabId fun cur =>
    let edited := if cur.editedTurnIds.contains turnId then cur.editedTurnIds else turnId :: cur.editedTurnIds
    let nextTurns := cur.turns.map fun turn =>
      if turn.id == turnId then { turn with chatContent := some chatContent } else turn
    { cur with turns := nextTurns, editedTurnIds := edited }
  rt.addLog s!"[{tabId}] Edited turn {turnId}" .info
  rt.broadcastChatUpdated tabId
  return true

def handlePreferenceVote (rt : RuntimeState) (tabId : String) (vote? : Option PreferenceVoteData) :
    IO Unit := do
  let some t ← rt.getTab? tabId | return
  match vote? with
  | none =>
    if t.pendingVariantChoice.isSome then
      discard <| rt.modifyTab tabId fun cur => { cur with pendingVariantChoice := none }
      rt.broadcastChatUpdated tabId
  | some v =>
    if t.pendingVariantChoice != some v then
      discard <| rt.modifyTab tabId fun cur => { cur with pendingVariantChoice := some v }
      rt.addLog s!"Preference vote detected ({v.options.size} variants) on [{tabId}]" .warn
      rt.broadcastChatUpdated tabId

def extractCommandsFromParseResult (res : ParseResult) : Array ToolCommand :=
  (Common.extractExecutableItems res).foldl (fun acc item =>
    match item with
    | .command tc => acc.push tc
    | _ => acc) #[]

/-- Extract explicit auto-exec commands from a turn (`EXECUTE`/`WRITE`/`CD`/`DELETE`/`tool_calls`/single `ailib` python). -/
def extractTurnAutoCommands (turn : ExtractedTurn) : Array ToolCommand :=
  extractCommandsFromParseResult (AiResponseParser.parseResponse (turnFullMarkdown turn))

def formatAutoExecutionErrors (turn : ExtractedTurn) : String := Id.run do
  let items := Common.extractExecutableItems (AiResponseParser.parseResponse (turnFullMarkdown turn))
  let errors := items.filterMap fun
    | .unsupportedTool err =>
      if err.name.isEmpty && err.path.isEmpty then
        some "Malformed tool_calls JSON at $; the call was preserved and not executed."
      else
        some s!"Unsupported tool call at {err.path} ({err.reason}): {err.name.copy}"
    | .parseError err => some s!"Tool call parse error: {err}"
    | .command _ => none
  if errors.isEmpty then return ""
  return "The following tool calls were not executed. Use only supported tools and valid arguments:\n" ++
    String.intercalate "\n" errors

def determineBatchAction (cmds : Array ToolCommand) : CodeBlockAction :=
  if cmds.all fun cmd => match cmd with
    | .core (.write ..) | .ailib (.writeNewFile ..) => true
    | _ => false
  then .write else .execute

/-- Extract manual commands from a turn (explicit commands if present, else runnable code blocks). -/
def extractTurnManualCommands (turn : ExtractedTurn) : Array ToolCommand :=
  let res := AiResponseParser.parseResponse (turnFullMarkdown turn)
  let explicit := extractCommandsFromParseResult res
  if !explicit.isEmpty then
    explicit
  else
    res.foldl (fun acc seg =>
      match seg with
      | .ok (.code (.known (.executable execLang)) codeNes _) =>
        acc.push (.core (.execute execLang codeNes ValidMinutesDuration.default1h))
      | _ => acc) #[]

/-- Enqueue a batch of `ToolCommand`s onto the global sequential queue. -/
def enqueueCommandBatch (rt : RuntimeState) (tabId : String) (cmds : Array ToolCommand)
    (autoSubmit : Bool := true) (blockId? : Option String := none)
    (action : CodeBlockAction := .execute) (initialReplies : Array String := #[]) : IO (Option Nat) := do
  if cmds.isEmpty then return none
  let action := if action == .execute then determineBatchAction cmds else action
  let batchId ← rt.allocBatch
  let tracker : BatchTracker := {
    batchId := batchId
    tabId := tabId
    total := cmds.size
    autoSubmit := autoSubmit
    blockId? := blockId?
    action := action
    replies := initialReplies
  }
  rt.batchTrackers.atomically (modify ((batchId, tracker) :: ·))
  rt.addRunningBlock blockId?
  rt.queue.atomically do
    let mut q ← get
    for cmd in cmds do
      let (q', _) := enqueue q tabId cmd batchId blockId? action autoSubmit
      q := q'
    set q
  rt.notifyWorker
  rt.broadcastTaskUpdated
  rt.broadcastChatUpdated tabId
  rt.bumpVersion
  return some batchId

def checkAndDispatchSettledTurns (rt : RuntimeState) (tabId : String) : IO Unit := do
  let some t ← rt.getTab? tabId | return
  if t.isPrinting || t.turns.isEmpty || t.pendingVariantChoice.isSome then
    return
  let some latest := t.turns.back? | return
  if latest.type == .user || t.handledTurnIds.contains latest.id || latest.status != .completed then
    return
  let cmds := extractTurnAutoCommands latest
  let errors := formatAutoExecutionErrors latest
  if cmds.isEmpty then
    discard <| rt.modifyTab tabId fun cur => { cur with handledTurnIds := latest.id :: cur.handledTurnIds }
    if t.autoExecute && !errors.isEmpty then
      rt.addLog s!"Rejected unsupported or malformed tool calls in turn {suffix6 latest.id}" .error
      if !(← rt.sendSubmitPrompt tabId errors) then
        rt.addLog s!"Failed to send tool-call diagnostics to [{tabId}]" .warn
    return
  if !t.autoExecute then
    rt.addLog s!"Auto-execute disabled: {cmds.size} command(s) in turn {suffix6 latest.id} awaiting manual run" .warn
    return
  discard <| rt.modifyTab tabId fun cur => { cur with handledTurnIds := latest.id :: cur.handledTurnIds }
  rt.addLog s!"Found {cmds.size} command(s) in turn {suffix6 latest.id} for [{tabId}]" .info
  discard <| enqueueCommandBatch rt tabId cmds true none .execute (if errors.isEmpty then #[] else #[errors])

def dispatchCodeBlockExecution (rt : RuntimeState) (tabId turnId blockId : String)
    (autoSubmit : Bool := false) : IO (Except String Unit) := do
  let some t ← rt.getTab? tabId | return .error "Tab not found"
  let some turn := t.turns.find? (·.id == turnId) | return .error s!"Turn not found: {turnId}"
  let some cmds := extractTurnSegmentCommands turn blockId
    | return .error s!"Segment not found in turn {turnId}: {blockId}"
  if cmds.isEmpty then
    return .error s!"Segment {blockId} has no executable commands"
  rt.addLog s!"Queued {cmds.size} command(s) from {blockId} for [{tabId}]" .info
  discard <| enqueueCommandBatch rt tabId cmds autoSubmit (some blockId) .execute
  return .ok ()

def dispatchCodeBlockWrite (rt : RuntimeState) (tabId blockId path code : String) :
    IO (Except String Unit) := do
  let some _ ← rt.getTab? tabId | return .error s!"Tab not found: {tabId}"
  let cleaned := path.trimAscii.copy
  match ValidFilePath.fromString? cleaned with
  | none => return .error "File path is invalid or empty"
  | some vp =>
    rt.addLog s!"Queued WRITE ({cleaned}) for [{tabId}]" .info
    let cmd : ToolCommand := .ailib (.writeNewFile vp code false)
    discard <| enqueueCommandBatch rt tabId #[cmd] false (some blockId) .write
    return .ok ()

def dispatchTurnManualCommands (rt : RuntimeState) (tabId turnId : String)
    (selectedBlocks? : Option (Array SelectedBlockInput)) : IO (Except String Unit) := do
  let some t ← rt.getTab? tabId | return .error "Tab not found"
  let some turn := t.turns.find? (·.id == turnId) | return .error "Turn not found"
  match selectedBlocks? with
  | some blocks =>
    if !blocks.isEmpty then
      let mut allCmds : Array ToolCommand := #[]
      for b in blocks do
        match extractTurnSegmentCommands turn b.blockId with
        | some cmds => allCmds := allCmds ++ cmds
        | none => return .error s!"Segment not found in turn {turnId}: {b.blockId}"
      if allCmds.isEmpty then
        return .error "No executable commands in selected block(s)"
      let singleBlockId? := match blocks.toList with
        | [block] => some block.blockId
        | _ => none
      rt.addLog s!"Manually dispatched {allCmds.size} selected command(s) for [{tabId}]" .info
      discard <| enqueueCommandBatch rt tabId allCmds true singleBlockId? .execute
      return .ok ()
  | none => pure ()

  let cmds := extractTurnManualCommands turn
  if cmds.isEmpty then
    return .error "No executable commands found in turn"
  rt.addLog s!"Manually dispatched {cmds.size} command(s) from turn {suffix6 turn.id}" .info
  discard <| enqueueCommandBatch rt tabId cmds true none .execute
  return .ok ()

def applyUserVariantChoice (rt : RuntimeState) (tabId : String) (variantIndex : Nat) : IO Bool := do
  let some t ← rt.getTab? tabId | return false
  let some vote := t.pendingVariantChoice | return false
  let some opt := vote.options.find? (·.index == variantIndex) | return false
  let ok ← rt.sendSelectVariant tabId variantIndex opt.text
  if !ok then
    rt.addLog s!"Failed sending variant selection to [{tabId}]" .warn
    return false
  let newTurn : ExtractedTurn := {
    id := s!"chosen_variant_{variantIndex}_{t.turns.size}"
    type := .aiChat
    status := .completed
    chatContent := some opt.text
    codeBlocks := #[]
  }
  discard <| rt.modifyTab tabId fun cur =>
    { cur with
      pendingVariantChoice := none
      turns := cur.turns.push newTurn }
  let sideStr := match opt.side with | .left => "left" | .right => "right"
  rt.addLog s!"User selected variant #{variantIndex + 1} ({sideStr}) on [{tabId}]" .info
  checkAndDispatchSettledTurns rt tabId
  rt.broadcastChatUpdated tabId
  rt.bumpVersion
  return true

def cancelTask (rt : RuntimeState) (inp : CancelTaskIn) : IO CancelTaskOut := do
  let droppedPending ← rt.queue.atomically do
    let (q', dropped) := cancelPendingMatching (← get) inp.taskId inp.blockId
    set q'
    return dropped
  let mut cancelledId? : Option Nat := none
  for dt in droppedPending do
    cancelledId? := some dt.id
    rt.removeRunningBlock dt.blockId?
    if let some bid := dt.blockId? then
      rt.upsertCodeResult {
        tabId := dt.tabId
        blockId := bid
        action := dt.action
        ok := false
        exitCode := 130
        timedOut := false
        cancelled := true
        output := ""
        lang := dt.langLabel
        path := dt.displayPath
        formattedReply := none
      }
    let _ ← rt.batchTrackers.atomically do
      let list ← get
      set (list.map fun (bId, tr) =>
        if bId == dt.batchId then (bId, { tr with completedCount := tr.completedCount + 1, cancelled := true })
        else (bId, tr))

  let curTask? ← rt.currentTask.atomically get
  let cancels ← rt.cancels.atomically get
  let targetRunning? : Option (Nat × CancelToken) :=
    match inp.taskId with
    | some tid => cancels.find? (fun p => p.1 == tid)
    | none =>
      match inp.blockId with
      | some _ =>
        match curTask? with
        | some ct => cancels.find? (fun p => p.1 == ct.taskId)
        | none => none
      | none =>
        match curTask? with
        | some ct => cancels.find? (fun p => p.1 == ct.taskId)
        | none => cancels.head?

  let matchesBlock : Bool ← match inp.blockId, curTask? with
    | some bid, some ct =>
      let trs ← rt.batchTrackers.atomically get
      pure <| trs.any fun (_, tr) => tr.tabId == ct.tabId && tr.blockId? == some bid
    | none, _ => pure true
    | some _, none => pure false

  if matchesBlock then
    if let some (tid, tok) := targetRunning? then
      cancelledId? := some tid
      rt.cancelledTaskIds.atomically (modify (tid :: ·))
      tok.cancel

  if cancelledId?.isSome then
    rt.broadcastTaskUpdated
    rt.bumpVersion
    return { ok := true, cancelledTaskId := cancelledId? }
  else
    return { ok := false, cancelledTaskId := none }

end Server
