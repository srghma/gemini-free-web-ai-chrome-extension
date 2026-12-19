module

public import Std.Async
public import AiResponseParser
public import Common.CommandExec
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.MoveQueuedPrompt.In
public import Server.State
public import Server.Logger
public import Server.RateLimiter

@[expose] public section

namespace Server

open Std.Async
open AiResponseParser
open ApiTypes.Common.Turn
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.MoveQueuedPrompt

inductive DrainDecision where
  | skip
  | sendSingle (item : QueuedPromptItem)
  | sendCombined (items : Array QueuedPromptItem) (combinedText : String)
  deriving Repr, BEq

def latestTurnHasCommands (timeout : ValidMinutesDuration) (t : TabState) : Bool :=
  match t.turns.back? with
  | none => false
  | some latest =>
    if latest.type == .user then false
    else
      let items := Common.extractExecutableItems
        (AiResponseParser.parseResponseWithDefault timeout (turnFullMarkdown latest))
      items.any fun
        | .command _ => true
        | _ => false

def hasActiveOrQueuedCommandBatch (rt : RuntimeState) (tabId : String) : IO Bool := do
  if let some ct ← rt.currentTask.atomically get then
    if ct.tabId == tabId then return true
  let q ← rt.queue.atomically get
  return q.pending.any (·.tabId == tabId)

def decideQueueDrain (timeout : ValidMinutesDuration) (t : TabState) (cfg : PromptQueueConfig) (hasActiveBatch : Bool) :
    DrainDecision :=
  if t.promptQueue.isEmpty then .skip
  else if !cfg.autoSend then .skip
  else if t.isPrinting then .skip
  else if t.pendingVariantChoice.isSome then .skip
  else if hasActiveBatch then .skip
  else if cfg.onlyIfNoCommands && latestTurnHasCommands timeout t then .skip
  else if cfg.pauseOnError && t.lastCommandFailed then .skip
  else if cfg.combineAll then
    let items := t.promptQueue
    let combined := String.intercalate "\n\n" (items.toList.map (·.text))
    .sendCombined items combined
  else
    match t.promptQueue[0]? with
    | some first => .sendSingle first
    | none => .skip

def bumpPromptQueueGen (rt : RuntimeState) (tabId : String) : IO Nat :=
  rt.promptQueueGen.atomically do
    let list ← get
    let cur := (list.find? (·.1 == tabId)).map (·.2) |>.getD 0
    let next := cur + 1
    set ((tabId, next) :: list.filter (·.1 != tabId))
    return next

def cancelPromptQueueTimer (rt : RuntimeState) (tabId : String) : IO Unit :=
  discard <| bumpPromptQueueGen rt tabId

def setPromptQueueDelayStatus (rt : RuntimeState) (tabId : String) (delayMs : Option Nat) : IO Unit := do
  let some tab ← rt.getTab? tabId | return
  if tab.promptQueueDelayMs == delayMs then return
  discard <| rt.modifyTab tabId fun cur => { cur with promptQueueDelayMs := delayMs }
  rt.broadcastChatUpdated tabId

def isCurrentGen (rt : RuntimeState) (tabId : String) (gen : Nat) : IO Bool :=
  rt.promptQueueGen.atomically do
    let list ← get
    return (list.find? (·.1 == tabId)).map (·.2) == some gen

/-- Try consuming a rate-limit slot; returns `ok true` if allowed, `ok false` with waitMs if throttled. -/
def tryConsumeRateLimit (rt : RuntimeState) (tabId : String) : IO (Except Nat Unit) := do
  let maxRpm ← rt.maxRpm.get
  let nowMs ← IO.monoMsNow
  rt.rateLimiter.atomically do
    let st ← get
    let (ok, st') := st.tryConsume tabId maxRpm nowMs
    set st'
    if ok then
      return .ok ()
    else
      return .error (st'.waitMs tabId maxRpm nowMs)

mutual
  partial def schedulePromptQueueDrain (rt : RuntimeState) (tabId : String)
      (reschedule : Bool := false) : IO Unit := do
    let some t ← rt.getTab? tabId | return
    let s ← rt.settings.atomically get
    let timeout ← rt.effectiveTimeout t
    let hasBatch ← hasActiveOrQueuedCommandBatch rt tabId
    match decideQueueDrain timeout t s.promptQueue hasBatch with
    | .skip =>
      cancelPromptQueueTimer rt tabId
      setPromptQueueDelayStatus rt tabId none
    | _ =>
      let alreadyScheduled ← rt.promptQueueGen.atomically do
        let list ← get
        return (list.find? (·.1 == tabId)).map (·.2)
      if !reschedule && alreadyScheduled.isSome then
        return
      let gen ← bumpPromptQueueGen rt tabId
      let delayMs := s.promptQueue.delayMs
      setPromptQueueDelayStatus rt tabId (if delayMs > 0 then some delayMs else none)
      spawnDrainTimer rt tabId gen delayMs

  partial def spawnDrainTimer (rt : RuntimeState) (tabId : String) (gen delayMs : Nat) :
      IO Unit := do
    let _ ← IO.asTask (prio := .dedicated) (show IO Unit from do
      if delayMs > 0 then
        Async.block (Std.Async.sleep (.ofNat delayMs))
      if ← rt.shutdown.get then return
      if !(← isCurrentGen rt tabId gen) then return
      drainPromptQueueNow rt tabId gen)
    pure ()

  partial def drainPromptQueueNow (rt : RuntimeState) (tabId : String) (gen : Nat) :
      IO Unit := do
    if !(← isCurrentGen rt tabId gen) then return
    setPromptQueueDelayStatus rt tabId none
    let some t ← rt.getTab? tabId | return
    let s ← rt.settings.atomically get
    let timeout ← rt.effectiveTimeout t
    let hasBatch ← hasActiveOrQueuedCommandBatch rt tabId
    match decideQueueDrain timeout t s.promptQueue hasBatch with
    | .skip =>
      rt.promptQueueGen.atomically (modify (·.filter (·.1 != tabId)))
    | .sendCombined items combinedText =>
      match ← tryConsumeRateLimit rt tabId with
      | .error waitMs =>
        let maxRpm ← rt.maxRpm.get
        rt.addLog s!"[{tabId}] Rate limited ({maxRpm} RPM); delaying queued prompts by {waitMs}ms" .warn
        let nextGen ← bumpPromptQueueGen rt tabId
        spawnDrainTimer rt tabId nextGen (waitMs + 50)
      | .ok () =>
        rt.promptQueueGen.atomically (modify (·.filter (·.1 != tabId)))
        if ← rt.sendSubmitPrompt tabId combinedText then
          let dropCount := items.size
          discard <| rt.modifyTab tabId fun cur =>
            { cur with
              lastCommandFailed := false
              promptQueue := cur.promptQueue.extract dropCount cur.promptQueue.size }
          rt.broadcastChatUpdated tabId
          rt.addLog s!"Auto-sent {dropCount} combined queued prompt(s) to [{tabId}]" .success
        else
          rt.addLog s!"Failed to auto-send queued prompt(s) to [{tabId}]" .warn
    | .sendSingle next =>
      match ← tryConsumeRateLimit rt tabId with
      | .error waitMs =>
        let maxRpm ← rt.maxRpm.get
        rt.addLog s!"[{tabId}] Rate limited ({maxRpm} RPM); delaying queued prompt by {waitMs}ms" .warn
        let nextGen ← bumpPromptQueueGen rt tabId
        spawnDrainTimer rt tabId nextGen (waitMs + 50)
      | .ok () =>
        rt.promptQueueGen.atomically (modify (·.filter (·.1 != tabId)))
        if ← rt.sendSubmitPrompt tabId next.text then
          discard <| rt.modifyTab tabId fun cur =>
            { cur with
              lastCommandFailed := false
              promptQueue := cur.promptQueue.extract 1 cur.promptQueue.size }
          rt.broadcastChatUpdated tabId
          rt.addLog s!"Auto-sent queued prompt to [{tabId}]" .success
        else
          rt.addLog s!"Failed to auto-send queued prompt to [{tabId}]" .warn
end

def enqueuePrompt (rt : RuntimeState) (tabId text : String) : IO (Option QueuedPromptItem) := do
  let trimmed := text.trimAscii.copy
  if trimmed.isEmpty then return none
  let ns ← IO.monoNanosNow
  let ts ← nowIsoCompact
  let item : QueuedPromptItem := {
    id := s!"pq_{ns}"
    text := trimmed
    createdAt := ← nowIsoSec
  }
  let _ := ts
  let updated? ← rt.modifyTab tabId fun t =>
    { t with promptQueue := t.promptQueue.push item }
  match updated? with
  | none => return none
  | some t' =>
    rt.addLog s!"Queued prompt #{t'.promptQueue.size} for [{tabId}]" .info
    schedulePromptQueueDrain rt tabId
    return some item

def removeQueuedPrompt (rt : RuntimeState) (tabId itemId : String) : IO Bool := do
  let some t ← rt.getTab? tabId | return false
  if !t.promptQueue.any (·.id == itemId) then return false
  let updated? ← rt.modifyTab tabId fun cur =>
    { cur with promptQueue := cur.promptQueue.filter (·.id != itemId) }
  if let some t' := updated? then
    if t'.promptQueue.isEmpty then
      cancelPromptQueueTimer rt tabId
    rt.addLog s!"Removed queued prompt from [{tabId}]" .info
    return true
  return false

def updateQueuedPrompt (rt : RuntimeState) (tabId itemId text : String) : IO Bool := do
  let trimmed := text.trimAscii.copy
  if trimmed.isEmpty then return false
  let some t ← rt.getTab? tabId | return false
  if !t.promptQueue.any (·.id == itemId) then return false
  discard <| rt.modifyTab tabId fun cur =>
    { cur with promptQueue := cur.promptQueue.map fun item =>
        if item.id == itemId then { item with text := trimmed } else item }
  rt.addLog s!"Updated queued prompt in [{tabId}]" .info
  return true

def clearPromptQueue (rt : RuntimeState) (tabId : String) : IO Nat := do
  let some t ← rt.getTab? tabId | return 0
  let cnt := t.promptQueue.size
  if cnt == 0 then return 0
  discard <| rt.modifyTab tabId fun cur => { cur with promptQueue := #[] }
  cancelPromptQueueTimer rt tabId
  rt.addLog s!"Cleared {cnt} queued prompt(s) for [{tabId}]" .info
  return cnt

def moveQueuedPrompt (rt : RuntimeState) (tabId itemId : String) (dir : MoveDirection) : IO Bool := do
  let some t ← rt.getTab? tabId | return false
  let idx? := t.promptQueue.findIdx? (·.id == itemId)
  match idx? with
  | none => return false
  | some idx =>
    let targetIdx? : Option Nat := match dir with
      | .up => if idx > 0 then some (idx - 1) else none
      | .down => if idx + 1 < t.promptQueue.size then some (idx + 1) else none
    match targetIdx? with
    | none => return false
    | some targetIdx =>
      discard <| rt.modifyTab tabId fun cur =>
        let arr := cur.promptQueue
        if h1 : idx < arr.size then
          if h2 : targetIdx < arr.size then
            let a := arr[idx]
            let b := arr[targetIdx]
            let arr1 := arr.set idx b
            if h2' : targetIdx < arr1.size then
              { cur with promptQueue := arr1.set targetIdx a h2' }
            else cur
          else cur
        else cur
      rt.broadcastChatUpdated tabId
      rt.bumpVersion
      return true

def sendQueuedPromptNow (rt : RuntimeState) (tabId itemId : String) : IO Bool := do
  let some t ← rt.getTab? tabId | return false
  if t.promptQueue.isEmpty then return false
  let idx? := if itemId.isEmpty then some 0 else t.promptQueue.findIdx? (·.id == itemId)
  match idx? with
  | none => return false
  | some idx =>
    let some item := t.promptQueue[idx]? | return false
    match ← tryConsumeRateLimit rt tabId with
    | .error waitMs =>
      let maxRpm ← rt.maxRpm.get
      rt.addLog s!"[{tabId}] Rate limited ({maxRpm} RPM); wait {waitMs}ms before sending queued prompt" .warn
      return false
    | .ok () => pure ()
    if ← rt.sendSubmitPrompt tabId item.text then
      discard <| rt.modifyTab tabId fun cur =>
        let filtered := cur.promptQueue.filter (·.id != item.id)
        { cur with promptQueue := filtered, lastCommandFailed := false }
      cancelPromptQueueTimer rt tabId
      rt.addLog s!"Sent queued prompt now to [{tabId}]" .info
      return true
    else
      rt.addLog s!"Failed to send queued prompt to [{tabId}]" .warn
      return false

end Server
