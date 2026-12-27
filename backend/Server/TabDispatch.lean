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

/-- Preserve every turn while giving ID collisions deterministic, unique IDs. -/
def ensureUniqueTurnIds (turns : Array ExtractedTurn) : Array ExtractedTurn :=
  Id.run do
    let reservedIds : List String := turns.toList.map (·.id)
    let mut usedIds : List String := []
    let mut result : Array ExtractedTurn := #[]
    for turn in turns do
      let mut id := turn.id
      let mut suffix := 1
      while usedIds.contains id || (id != turn.id && reservedIds.contains id) do
        id := s!"{turn.id}_{suffix}"
        suffix := suffix + 1
      usedIds := id :: usedIds
      result := result.push (if id == turn.id then turn else { turn with id := id })
    return result

def mergeTabTurns (session : TabState) (incoming : Array ExtractedTurn) : TabState :=
  let edited := session.editedTurnIds
  let incoming := ensureUniqueTurnIds incoming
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
def extractTurnAutoCommands (defaultTimeout : ValidMinutesDuration) (turn : ExtractedTurn) : Array ToolCommand :=
  extractCommandsFromParseResult (AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn))

def formatAutoExecutionErrors (defaultTimeout : ValidMinutesDuration) (turn : ExtractedTurn) : String := Id.run do
  let items := Common.extractExecutableItems (AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn))
  let errors := items.filterMap fun
    | .unsupportedTool err =>
      if err.name.isEmpty && err.path.isEmpty then
        some "Malformed tool_calls JSON at $; the call was preserved and not executed."
      else
        some s!"Unsupported tool call at {err.path} ({err.reason}): {err.name.copy}"
    | .parseError err => some s!"Tool call parse error: {AiResponseParser.formatErroredSegment defaultTimeout err}"
    | .command _ => none
  if errors.isEmpty then return ""
  return "Invalid input: the following tool calls were rejected and were not executed. Use only supported tools and valid arguments:\n" ++
    String.intercalate "\n" errors

def determineBatchAction (cmds : Array ToolCommand) : CodeBlockAction :=
  if cmds.all fun cmd => match cmd with
    | .core (.write ..) | .ailib (.writeNewFile ..) => true
    | _ => false
  then .write else .execute

/-- Extract manual commands from a turn (explicit commands if present, else runnable code blocks). -/
def extractTurnManualCommands (defaultTimeout : ValidMinutesDuration) (turn : ExtractedTurn) : Array ToolCommand :=
  let res := AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn)
  let explicit := extractCommandsFromParseResult res
  if !explicit.isEmpty then
    explicit
  else
    res.foldl (fun acc seg =>
      match seg with
      | .ok (.code (.known (.executable execLang)) codeNes _) =>
        acc.push (.core (.execute execLang codeNes defaultTimeout))
      | _ => acc) #[]

def segmentIndexForBlock (turnId blockId : String) : Option Nat :=
  let segmentPrefix := turnId ++ "_seg_"
  if blockId.startsWith segmentPrefix then
    (blockId.drop segmentPrefix.length).toString.toNat?
  else none

def selectParseSegments (turnId : String) (selectedBlocks? : Option (Array SelectedBlockInput))
    (result : ParseResult) : ParseResult :=
  match selectedBlocks? with
  | none => result
  | some blocks =>
    let selectedIndices := blocks.filterMap fun block => segmentIndexForBlock turnId block.blockId
    result.zipIdx.filterMap fun (item, index) =>
      if selectedIndices.contains index then some item
      else match item with
        | .error _ => some item
        | .ok _ => none

def manualPlanFromParseResult (defaultTimeout : ValidMinutesDuration) (result : ParseResult) : Plan :=
  let plan := Plan.ofParseResult result
  if !plan.commands.isEmpty then plan
  else
    result.filterMap fun
      | .error err => some (.error err)
      | .ok (.code (.known (.executable lang)) code _) =>
        some (.ok (.command (.execute lang code defaultTimeout)))
      | _ => none

/-- Enqueue a batch of `ToolCommand`s onto the global sequential queue. -/
def enqueueCommandBatch (rt : RuntimeState) (tabId : String) (cmds : Array ToolCommand)
    (autoSubmit : Bool := true) (blockId? : Option String := none)
    (action : CodeBlockAction := .execute) (initialReplies : Array String := #[])
    (plan? : Option Plan := none) : IO (Option Nat) := do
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
    plan? := plan?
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
  let resetLoopHistory : Bool := match t.loopAutodetectionPrevRunTurnId with
    | none => latest.type == .user
    | some previousId =>
      match t.turns.toList.dropWhile (fun turn => turn.id != previousId) with
      | [] => true -- Previous turn disappeared from the retained conversation history.
      | _ :: afterPrevious => afterPrevious.any (fun turn => turn.type == .user)
  if resetLoopHistory then
    discard <| rt.modifyTab tabId fun cur =>
      { cur with
        loopAutodetectionPrevRunData := .prevRunHadOnlyErrorsOrWasEmpty
        loopAutodetectionPrevRunTurnId := none }
  if latest.type == .user || t.handledTurnIds.contains latest.id || latest.status != .completed then
    return
  let previousRunData : LoopAutodetectionPrevRunData :=
    if resetLoopHistory then .prevRunHadOnlyErrorsOrWasEmpty else t.loopAutodetectionPrevRunData
  let effectiveTimeout ← rt.effectiveTimeout t
  let parseRes := AiResponseParser.parseResponseWithDefault effectiveTimeout (turnFullMarkdown latest)
  let plan := Plan.ofParseResult parseRes
  if plan.isEmpty then
    -- A plain AI response without tool calls or errors is a successfully
    -- finished turn: mark it handled and reset loop history, but leave
    -- auto-execute untouched.
    discard <| rt.modifyTab tabId fun cur =>
      { cur with
        handledTurnIds := latest.id :: cur.handledTurnIds
        loopAutodetectionPrevRunData := .prevRunHadOnlyErrorsOrWasEmpty
        loopAutodetectionPrevRunTurnId := none }
    if t.autoExecute then
      rt.addLog s!"No executable commands or errors in turn {suffix6 latest.id}; left auto-execute unchanged for [{tabId}]" .info
    return
  let cmds := plan.commands
  if cmds.isEmpty then
    discard <| rt.modifyTab tabId fun cur =>
      { cur with
        handledTurnIds := latest.id :: cur.handledTurnIds
        loopAutodetectionPrevRunData := .prevRunHadOnlyErrorsOrWasEmpty
        loopAutodetectionPrevRunTurnId := none }
    if t.autoExecute then
      if let some fp := FulfilledPlan.ofPlanAndResults plan #[] then
        if let some errReply := FulfilledPlan.render effectiveTimeout fp then
          rt.addLog s!"Rejected unsupported or malformed tool calls in turn {suffix6 latest.id}" .error
          if !(← rt.sendSubmitPrompt tabId errReply.toString) then
            rt.addLog s!"Failed to send tool-call diagnostics to [{tabId}]" .warn
    return
  if !t.autoExecute then
    rt.addLog s!"Auto-execute disabled: {cmds.size} command(s) in turn {suffix6 latest.id} awaiting manual run" .warn
    return
  let curRunData := LoopAutodetectionPrevRunData.ofPlan plan
  let isLoop := match previousRunData, curRunData with
    | .prevRunHadCommands prev, .prevRunHadCommands cur => prev == cur
    | _, _ => false
  if isLoop then
    discard <| rt.modifyTab tabId fun cur =>
      { cur with
        autoExecute := false
        handledTurnIds := latest.id :: cur.handledTurnIds }
    rt.addLog s!"Detected repeated command batch in turn {suffix6 latest.id}; disabled auto-execute for [{tabId}]" .warn
    rt.broadcastChatUpdated tabId
    rt.bumpVersion
    return
  discard <| rt.modifyTab tabId fun cur =>
    { cur with
      handledTurnIds := latest.id :: cur.handledTurnIds
      loopAutodetectionPrevRunData := curRunData
      loopAutodetectionPrevRunTurnId := some latest.id }
  rt.addLog s!"Found {cmds.size} command(s) in turn {suffix6 latest.id} for [{tabId}]" .info
  discard <| enqueueCommandBatch rt tabId cmds true none .execute #[] (some plan)

def dispatchCodeBlockExecution (rt : RuntimeState) (tabId turnId blockId : String)
    (autoSubmit : Bool := false) : IO (Except String Unit) := do
  let some t ← rt.getTab? tabId | return .error "Tab not found"
  let some turn := t.turns.find? (·.id == turnId) | return .error s!"Turn not found: {turnId}"
  let effectiveTimeout ← rt.effectiveTimeout t
  let some cmds := extractTurnSegmentCommands effectiveTimeout turn blockId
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
  let effectiveTimeout ← rt.effectiveTimeout t
  let parsed := AiResponseParser.parseResponseWithDefault effectiveTimeout (turnFullMarkdown turn)
  let plan := manualPlanFromParseResult effectiveTimeout
    (selectParseSegments turnId selectedBlocks? parsed)
  let allCmds := plan.commands
  if allCmds.isEmpty then
    return .error "No executable commands found in turn"
  match selectedBlocks? with
  | some blocks =>
    if !blocks.isEmpty then
      for b in blocks do
        if (segmentIndexForBlock turnId b.blockId).isNone then
          return .error s!"Segment not found in turn {turnId}: {b.blockId}"
      let singleBlockId? := match blocks.toList with
        | [block] => some block.blockId
        | _ => none
      rt.addLog s!"Manually dispatched {allCmds.size} selected command(s) for [{tabId}]" .info
      discard <| enqueueCommandBatch rt tabId allCmds true singleBlockId? .execute #[] (some plan)
      return .ok ()
  | none => pure ()

  rt.addLog s!"Manually dispatched {allCmds.size} command(s) from turn {suffix6 turn.id}" .info
  discard <| enqueueCommandBatch rt tabId allCmds true none .execute #[] (some plan)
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
