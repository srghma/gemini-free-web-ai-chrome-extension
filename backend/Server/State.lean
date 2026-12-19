module

public import Std.Sync.Mutex
public import Std.Sync.Channel
public import Std.Async
public import Lean.Data.Json
public import LeanTea.Net.WebSocketServer
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.Envelope.Out
public import ApiTypes.Extension.SubmitPrompt.Out
public import ApiTypes.Extension.StatusRunning.Out
public import ApiTypes.Extension.SelectVariant.Out
public import ApiTypes.Extension.TriggerExport.Out
public import TsJsonCodecExtra
public import Server.Config
public import Server.Task
public import Server.Queue
public import Server.Runner
public import Server.Settings
public import Server.Logger
public import Server.RateLimiter
public import Server.TurnParser

@[expose] public section

namespace Server

open AiResponseParser
open Std.Async
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.Envelope
open ApiTypes.Extension.SubmitPrompt
open ApiTypes.Extension.StatusRunning
open ApiTypes.Extension.SelectVariant
open ApiTypes.Extension.TriggerExport
open TsJsonCodecExtra

def maxUiLogs : Nat := 300
def maxCodeResults : Nat := 500

structure TabState where
  tabId : String
  createdAt : Nat := 0
  provider : Option String := none
  title : String := "Chat Tab"
  isPrinting : Bool := false
  buttonLabel : String := "Run"
  promptText : String := ""
  cwd : String
  autoExecute : Bool := true
  /-- Optional chat timeout override. `none` inherits the global setting. -/
  timeoutOverride : Option AiResponseParser.ValidMinutesDuration
  lastSeen : String := ""
  turns : Array ExtractedTurn := #[]
  editedTurnIds : List String := []
  handledTurnIds : List String := []
  /-- Previous auto-executed plan (without errors), used to detect consecutive AI command loops. -/
  loopAutodetectionPrevRunData : AiResponseParser.LoopAutodetectionPrevRunData := .prevRunHadOnlyErrorsOrWasEmpty
  loopAutodetectionPrevRunTurnId : Option String := none
  pendingVariantChoice : Option PreferenceVoteData := none
  tasksCompleted : Nat := 0
  tasksFailed : Nat := 0
  lastCommandFailed : Bool := false
  promptQueue : Array QueuedPromptItem := #[]
  /-- A server-scheduled auto-send delay currently in progress. -/
  promptQueueDelayMs : Option Nat := none
  deriving Inhabited

structure BatchTracker where
  batchId : Nat
  tabId : String
  total : Nat
  completedCount : Nat := 0
  autoSubmit : Bool := true
  blockId? : Option String := none
  action : CodeBlockAction := .execute
  plan? : Option AiResponseParser.Plan := none
  commandResults : Array AiResponseParser.FulfilledToolCommand := #[]
  replies : Array String := #[]
  batchOutputs : Array String := #[]
  allOk : Bool := true
  anyTimedOut : Bool := false
  lastFailCode : UInt32 := 0
  cancelled : Bool := false
  lastLang : String := ""
  lastPath : String := ""
  lastOutput : String := ""
  lastExitCode : UInt32 := 0
  lastTimedOut : Bool := false
  deriving Inhabited

structure RuntimeState where
  config : ServerConfig
  logger : FileLogger
  queue : Std.Mutex QueueState
  cancels : Std.Mutex (List (Nat × CancelToken))
  cancelledTaskIds : Std.Mutex (List Nat)
  tabs : Std.Mutex (List (String × TabState))
  nextCreatedAt : IO.Ref Nat
  extSockets : Std.Mutex (List (String × LeanTea.Net.WebSocketServer.Conn))
  uiSockets : Std.Mutex (List (Nat × LeanTea.Net.WebSocketServer.Conn))
  nextUiConnId : Std.Mutex Nat
  logs : Std.Mutex (Array LogEntryDto)
  codeResults : Std.Mutex (Array CodeBlockResultDto)
  runningBlockIds : Std.Mutex (Array String)
  currentTask : Std.Mutex (Option ActiveTaskDto)
  batchTrackers : Std.Mutex (List (Nat × BatchTracker))
  tasksCompleted : IO.Ref Nat
  tasksFailed : IO.Ref Nat
  nextBatch : Std.Mutex Nat
  settings : Std.Mutex PersistedDefaultSettings
  batchFailurePolicy : IO.Ref BatchFailurePolicy
  maxRpm : IO.Ref Nat
  rateLimiter : Std.Mutex RateLimiterState
  promptQueueGen : Std.Mutex (List (String × Nat))
  version : IO.Ref Nat
  waiters : Std.Mutex (List (IO.Promise Unit))
  wake : Std.Channel.Sync Unit
  shutdown : IO.Ref Bool
  homeDir : Option String

def RuntimeState.new (cfg : ServerConfig) : IO RuntimeState := do
  let logger ← FileLogger.new cfg
  let initSettings ← loadSettings cfg
  let queue ← Std.Mutex.new ({} : QueueState)
  let cancels ← Std.Mutex.new []
  let cancelledTaskIds ← Std.Mutex.new []
  let tabs ← Std.Mutex.new []
  let nextCreatedAt ← IO.mkRef 1
  let extSockets ← Std.Mutex.new []
  let uiSockets ← Std.Mutex.new []
  let nextUiConnId ← Std.Mutex.new 1
  let logs ← Std.Mutex.new #[]
  let codeResults ← Std.Mutex.new #[]
  let runningBlockIds ← Std.Mutex.new #[]
  let currentTask ← Std.Mutex.new none
  let batchTrackers ← Std.Mutex.new []
  let tasksCompleted ← IO.mkRef 0
  let tasksFailed ← IO.mkRef 0
  let nextBatch ← Std.Mutex.new 1
  let settings ← Std.Mutex.new initSettings
  let batchFailurePolicy ← IO.mkRef initSettings.batchFailurePolicy
  let maxRpm ← IO.mkRef initSettings.maxRpm
  let rateLimiter ← Std.Mutex.new ({} : RateLimiterState)
  let promptQueueGen ← Std.Mutex.new []
  let version ← IO.mkRef 1
  let waiters ← Std.Mutex.new []
  let wake ← Std.Channel.Sync.new (capacity := some 1)
  let shutdown ← IO.mkRef false
  let homeDir ← IO.getEnv "HOME"
  return {
    config := cfg
    logger := logger
    queue := queue
    cancels := cancels
    cancelledTaskIds := cancelledTaskIds
    tabs := tabs
    nextCreatedAt := nextCreatedAt
    extSockets := extSockets
    uiSockets := uiSockets
    nextUiConnId := nextUiConnId
    logs := logs
    codeResults := codeResults
    runningBlockIds := runningBlockIds
    currentTask := currentTask
    batchTrackers := batchTrackers
    tasksCompleted := tasksCompleted
    tasksFailed := tasksFailed
    nextBatch := nextBatch
    settings := settings
    batchFailurePolicy := batchFailurePolicy
    maxRpm := maxRpm
    rateLimiter := rateLimiter
    promptQueueGen := promptQueueGen
    version := version
    waiters := waiters
    wake := wake
    shutdown := shutdown
    homeDir := homeDir
  }

def RuntimeState.notifyWorker (rt : RuntimeState) : BaseIO Unit :=
  discard <| rt.wake.trySend ()

def RuntimeState.bumpVersion (rt : RuntimeState) : IO Unit := do
  rt.version.modify (· + 1)
  let ps ← rt.waiters.atomically do
    let list ← get
    set ([] : List (IO.Promise Unit))
    return list
  for p in ps do
    p.resolve ()

def RuntimeState.sendUiConn (conn : LeanTea.Net.WebSocketServer.Conn) (ev : FrontendWsOut) : IO Bool := do
  let txt := (Codec.encodeRaw frontendWsOutNamed.codec.codec ev).compress
  try
    conn.sendText txt
    return true
  catch e =>
    IO.eprintln s!"[State] Failed to send message on UI socket: {e}"
    return false

def RuntimeState.broadcastUi (rt : RuntimeState) (ev : FrontendWsOut) : IO Unit := do
  let conns ← rt.uiSockets.atomically get
  if conns.isEmpty then return
  let txt := (Codec.encodeRaw frontendWsOutNamed.codec.codec ev).compress
  let mut deadIds : List Nat := []
  for (cid, conn) in conns do
    try
      conn.sendText txt
    catch e =>
      IO.eprintln s!"[State] Failed to send message to UI socket {cid}: {e}"
      deadIds := cid :: deadIds
  if !deadIds.isEmpty then
    rt.uiSockets.atomically do
      set ((← get).filter (fun (cid, _) => !deadIds.contains cid))

def RuntimeState.addLog (rt : RuntimeState) (message : String) (level : LogLevel := .info) : IO Unit := do
  let ts ← nowIsoSec
  let entry : LogEntryDto := { ts, level, message }
  rt.logs.atomically do
    let cur ← get
    let next := cur.push entry
    if next.size > maxUiLogs then
      set (next.extract (next.size - maxUiLogs) next.size)
    else
      set next
  rt.broadcastUi (.logAppended entry)
  rt.bumpVersion

def RuntimeState.getLogRotation (rt : RuntimeState) : IO LogRotationConfig := do
  let s ← rt.settings.atomically get
  return s.logRotation

def RuntimeState.allocBatch (rt : RuntimeState) : IO Nat :=
  rt.nextBatch.atomically do
    let n ← get
    set (n + 1)
    return n

def RuntimeState.getOrCreateTabWithFlag (rt : RuntimeState) (tabId : String) : IO (TabState × Bool) := do
  let st ← rt.settings.atomically get
  let ts ← nowIsoSec
  let createdSeq ← rt.nextCreatedAt.modifyGet fun n => (n, n + 1)
  rt.tabs.atomically do
    let list ← get
    match list.find? (fun p => p.1 == tabId) with
    | some (_, existing) => return (existing, false)
    | none =>
      let tab : TabState := {
        tabId := tabId
        createdAt := createdSeq
        cwd := st.cwd
        autoExecute := st.autoExecute
        timeoutOverride := none
        lastSeen := ts
      }
      set (list ++ [(tabId, tab)])
      return (tab, true)

def RuntimeState.getOrCreateTab (rt : RuntimeState) (tabId : String) : IO TabState := do
  let (tab, _) ← rt.getOrCreateTabWithFlag tabId
  return tab

def RuntimeState.getTab? (rt : RuntimeState) (tabId : String) : IO (Option TabState) :=
  rt.tabs.atomically do
    let list ← get
    return (list.find? (fun p => p.1 == tabId)).map (·.2)

def RuntimeState.modifyTab (rt : RuntimeState) (tabId : String) (f : TabState → TabState) :
    IO (Option TabState) :=
  rt.tabs.atomically do
    let list ← get
    let mut updated : Option TabState := none
    let mut nextList : List (String × TabState) := []
    for (id, t) in list do
      if id == tabId then
        let t' := f t
        updated := some t'
        nextList := nextList ++ [(id, t')]
      else
        nextList := nextList ++ [(id, t)]
    set nextList
    return updated

def RuntimeState.upsertCodeResult (rt : RuntimeState) (res : CodeBlockResultDto) : IO Unit := do
  rt.codeResults.atomically do
    let arr ← get
    let filtered := arr.filter (fun r => !(r.tabId == res.tabId && r.blockId == res.blockId))
    let next := filtered.push res
    if next.size > maxCodeResults then
      set (next.extract (next.size - maxCodeResults) next.size)
    else
      set next
  rt.broadcastUi (.codeResultUpdated res)

def RuntimeState.addRunningBlock (rt : RuntimeState) (blockId? : Option String) : IO Unit := do
  if let some bid := blockId? then
    rt.runningBlockIds.atomically do
      let arr ← get
      if !arr.contains bid then
        set (arr.push bid)

def RuntimeState.removeRunningBlock (rt : RuntimeState) (blockId? : Option String) : IO Unit := do
  if let some bid := blockId? then
    rt.runningBlockIds.atomically do
      let arr ← get
      set (arr.filter (· != bid))

def RuntimeState.sendWsCodec {α : Type} (rt : RuntimeState) (tabId : String)
    (c : TsNamedCodec α) (val : α) : IO Bool := do
  let conn? ← rt.extSockets.atomically do
    let list ← get
    return (list.find? (fun p => p.1 == tabId)).map (·.2)
  match conn? with
  | none => return false
  | some conn =>
    let txt := (Codec.encodeRaw c.codec.codec val).compress
    try
      conn.sendText txt
      let rot ← rt.getLogRotation
      rt.logger.logRawWs "SEND" tabId txt rot
      return true
    catch e =>
      IO.eprintln s!"[State] Failed to send message to ext socket {tabId}: {e}"
      rt.extSockets.atomically do
        set ((← get).filter (fun p => p.1 != tabId))
      return false

def RuntimeState.sendStatusRunning (rt : RuntimeState) (tabId type : String) (timeoutSec : Nat) :
    IO Unit := do
  discard <| rt.sendWsCodec tabId statusRunningOutNamed { type := type, timeout := timeoutSec }

def RuntimeState.sendSubmitPrompt (rt : RuntimeState) (tabId text : String) : IO Bool :=
  rt.sendWsCodec tabId submitPromptOutNamed { tabId := tabId, text := text }

def RuntimeState.sendSelectVariant (rt : RuntimeState) (tabId : String) (variantIndex : Nat)
    (selectedText : String) : IO Bool :=
  rt.sendWsCodec tabId selectVariantOutNamed
    { tabId := tabId, variantIndex := variantIndex, selectedText := selectedText }

def RuntimeState.sendTriggerExport (rt : RuntimeState) (tabId : String) : IO Bool :=
  rt.sendWsCodec tabId triggerExportOutNamed { tabId := tabId }

def buildTabDto (q : QueueState) (curTask : Option ActiveTaskDto)
    (globalTimeout : ValidMinutesDuration) (t : TabState) :
    TabSessionDto :=
  let tabPending := q.pending.foldl (fun acc task =>
    if task.tabId == t.tabId then acc + 1 else acc) 0
  let tabRunning := match curTask with
    | some ct => if ct.tabId == t.tabId then 1 else 0
    | none => 0
  { tabId := t.tabId
    createdAt := t.createdAt
    provider := t.provider
    title := t.title
    isPrinting := t.isPrinting
    buttonLabel := t.buttonLabel
    promptText := t.promptText
    cwd := t.cwd
    autoExecute := t.autoExecute
    lastSeen := t.lastSeen
    turns := t.turns
    parsedTurns := t.turns.map (parseTurnToDto (t.timeoutOverride.getD globalTimeout))
    pendingVariantChoice := t.pendingVariantChoice
    tasksCompleted := t.tasksCompleted
    tasksFailed := t.tasksFailed
    queueDepth := tabPending + tabRunning
    promptQueue := t.promptQueue
    timeoutOverride := t.timeoutOverride
    promptQueueDelayMs := t.promptQueueDelayMs }

def RuntimeState.effectiveTimeout (rt : RuntimeState) (t : TabState) : IO ValidMinutesDuration := do
  let s ← rt.settings.atomically get
  return t.timeoutOverride.getD s.defaultTimeout

def RuntimeState.broadcastChatCreated (rt : RuntimeState) (tabId : String) : IO Unit := do
  let some t ← rt.getTab? tabId | return
  let q ← rt.queue.atomically get
  let curTask ← rt.currentTask.atomically get
  let s ← rt.settings.atomically get
  let globalTimeout := s.defaultTimeout
  rt.broadcastUi (.chatCreated (buildTabDto q curTask globalTimeout t))

def RuntimeState.broadcastChatUpdated (rt : RuntimeState) (tabId : String) : IO Unit := do
  let some t ← rt.getTab? tabId | return
  let q ← rt.queue.atomically get
  let curTask ← rt.currentTask.atomically get
  let s ← rt.settings.atomically get
  let globalTimeout := s.defaultTimeout
  rt.broadcastUi (.chatUpdated (buildTabDto q curTask globalTimeout t))

def RuntimeState.broadcastChatRemoved (rt : RuntimeState) (tabId : String) : IO Unit :=
  rt.broadcastUi (.chatRemoved { tabId })

def RuntimeState.broadcastTaskUpdated (rt : RuntimeState) : IO Unit := do
  let q ← rt.queue.atomically get
  let curTask ← rt.currentTask.atomically get
  let completed ← rt.tasksCompleted.get
  let failed ← rt.tasksFailed.get
  let runningBlockIds ← rt.runningBlockIds.atomically get
  let globalDepth := q.pending.size + (if curTask.isSome then 1 else 0)
  rt.broadcastUi (.taskUpdated {
    currentTask := curTask
    queueDepth := globalDepth
    tasksCompleted := completed
    tasksFailed := failed
    runningBlockIds := runningBlockIds
  })

def RuntimeState.broadcastSettingsUpdated (rt : RuntimeState) : IO Unit := do
  let s ← rt.settings.atomically get
  let failurePolicy ← rt.batchFailurePolicy.get
  let rpm ← rt.maxRpm.get
  rt.broadcastUi (.settingsUpdated {
    batchFailurePolicy := failurePolicy
    maxRpm := rpm
    promptQueue := s.promptQueue
    logRotation := s.logRotation
    defaultTimeout := s.defaultTimeout
  })

def RuntimeState.broadcastCodeResult (rt : RuntimeState) (res : CodeBlockResultDto) : IO Unit :=
  rt.broadcastUi (.codeResultUpdated res)

def RuntimeState.toGetStateOut (rt : RuntimeState) : IO GetStateOut := do
  let ver ← rt.version.get
  let completed ← rt.tasksCompleted.get
  let failed ← rt.tasksFailed.get
  let q ← rt.queue.atomically get
  let curTask ← rt.currentTask.atomically get
  let s ← rt.settings.atomically get
  let failurePolicy ← rt.batchFailurePolicy.get
  let rpm ← rt.maxRpm.get
  let serverCfg : ServerConfigDto := {
    autoExecute := s.autoExecute
    batchFailurePolicy := failurePolicy
    maxRpm := rpm
    promptQueue := s.promptQueue
    logRotation := s.logRotation
    defaultTimeout := s.defaultTimeout
  }
  let tabsList ← rt.tabs.atomically get
  let globalTimeout := s.defaultTimeout
  let tabDtos : Array TabSessionDto := tabsList.toArray.map (fun (_, t) => buildTabDto q curTask globalTimeout t)
  let logs ← rt.logs.atomically get
  let codeResults ← rt.codeResults.atomically get
  let runningBlockIds ← rt.runningBlockIds.atomically get
  let globalDepth := q.pending.size + (if curTask.isSome then 1 else 0)
  return {
    version := ver
    tasksCompleted := completed
    tasksFailed := failed
    queueDepth := globalDepth
    currentTask := curTask
    homeDir := rt.homeDir
    serverConfig := serverCfg
    tabs := tabDtos
    logs := logs
    codeResults := codeResults
    runningBlockIds := runningBlockIds
  }

def promiseSelector (p : IO.Promise Unit) : Selector Unit where
  tryFn := do
    if ← IO.hasFinished p.result? then
      return some ()
    else
      return none
  registerFn waiter := do
    let mapped := p.result?.map fun _ => ()
    discard <| BaseIO.chainTask mapped fun _ =>
      waiter.race (pure ()) (fun w => w.resolve (.ok ()))
  unregisterFn := pure ()

/-- Long-poll until `rt.version > since` or `timeoutMs` elapses. -/
def RuntimeState.waitForUpdate (rt : RuntimeState) (since : Nat) (timeoutMs : Nat := 25000) :
    IO GetStateOut := do
  if since == 0 || (← rt.version.get) > since then
    return ← rt.toGetStateOut
  let p ← IO.Promise.new
  rt.waiters.atomically (modify (p :: ·))
  if (← rt.version.get) > since then
    return ← rt.toGetStateOut
  Async.block do
    let sleepSel ← Selector.sleep (.ofNat timeoutMs)
    Selectable.one #[
      .case (promiseSelector p) (fun _ => pure ()),
      .case sleepSel (fun _ => pure ())
    ]
  rt.toGetStateOut

end Server
