module

public import Std.Async
public import Common.Formatter
public import ApiTypes.Frontend.GetState.Out
public import Server.State
public import Server.Queue
public import Server.Runner
public import Server.Logger
public import Server.PromptQueue
public import Server.TabDispatch

@[expose] public section

namespace Server

open Std.Async
open ApiTypes.Frontend.GetState

def appendTailLines (tail : Array String) (prefixTag chunk : String) : Array String := Id.run do
  let mut acc := tail
  for rawLine in chunk.splitOn "\n" do
    let line := rawLine.trimAsciiEnd.copy
    if !line.trimAscii.isEmpty then
      acc := acc.push (prefixTag ++ line)
      if acc.size > 15 then
        acc := acc.extract (acc.size - 15) acc.size
  return acc

def updateBatchTracker (rt : RuntimeState) (batchId : Nat)
    (f : BatchTracker → BatchTracker) : IO (Option BatchTracker) :=
  rt.batchTrackers.atomically do
    let list ← get
    let mut found : Option BatchTracker := none
    let mut next : List (Nat × BatchTracker) := []
    for (bid, tr) in list do
      if bid == batchId then
        let tr' := f tr
        found := some tr'
        next := next ++ [(bid, tr')]
      else
        next := next ++ [(bid, tr)]
    set next
    return found

def removeBatchTracker (rt : RuntimeState) (batchId : Nat) : IO Unit :=
  rt.batchTrackers.atomically (modify (·.filter (·.1 != batchId)))

def sendAutoReplyWithRateLimit (rt : RuntimeState) (tabId composite : String) : IO Bool := do
  while true do
    if ← rt.shutdown.get then return false
    match ← tryConsumeRateLimit rt tabId with
    | .ok () =>
      return ← rt.sendSubmitPrompt tabId composite
    | .error waitMs =>
      let maxRpm ← rt.maxRpm.get
      rt.addLog s!"[{tabId}] Rate limited ({maxRpm} RPM); waiting {waitMs}ms before submitting output" .warn
      Async.block (Std.Async.sleep (.ofNat (waitMs + 50)))
  return false

def finishBatch (rt : RuntimeState) (tr : BatchTracker) : IO Unit := do
  removeBatchTracker rt tr.batchId
  rt.removeRunningBlock tr.blockId?
  let replies := Common.groupReplies tr.replies.toList
  let writeOutput :=
    if tr.total > 1 then String.intercalate "\n\n" tr.batchOutputs.toList else tr.lastOutput
  let chatTimeout ← match ← rt.getTab? tr.tabId with
    | some tab => rt.effectiveTimeout tab
    | none => do
      let settings ← rt.settings.atomically get
      pure settings.defaultTimeout
  let autoComposite? : Option NonEmpty.String.NonEmptyString :=
    match tr.plan?.bind (fun plan => AiResponseParser.FulfilledPlan.ofPlanAndResults plan tr.commandResults) with
    | some fp => AiResponseParser.FulfilledPlan.render chatTimeout fp
    | none =>
      match NonEmpty.String.NonEmptyString.fromString? replies with
      | some r => some r
      | none =>
        if tr.action == .write && !writeOutput.isEmpty then
          NonEmpty.String.NonEmptyString.fromString? s!"OK (WRITE)\n{writeOutput}"
        else none
  if tr.cancelled then
    -- Preserve captured output in codeResults (with cancelled = true) and never submit to AI.
    if let some bid := tr.blockId? then
      let multi := tr.total > 1
      let combinedOut := if multi then String.intercalate "\n\n" tr.batchOutputs.toList else tr.lastOutput
      rt.upsertCodeResult {
        tabId := tr.tabId
        blockId := bid
        action := tr.action
        ok := false
        exitCode := tr.lastExitCode.toNat
        timedOut := tr.lastTimedOut
        cancelled := true
        output := combinedOut
        lang := if multi then "tool_calls" else tr.lastLang
        path := tr.lastPath
        formattedReply := if replies.isEmpty then none else some replies
      }
    rt.addLog s!"Cancelled batch for [{tr.tabId}] (suppressed AI reply)" .warn
    rt.broadcastTaskUpdated
    rt.broadcastChatUpdated tr.tabId
    rt.bumpVersion
    return

  -- Always update frontend with result when we have a blockId, regardless of autoSubmit.
  -- This ensures WRITE commands in auto-exec mode are visible to the user.
  if let some bid := tr.blockId? then
    let multi := tr.total > 1
    let combinedOut := if multi then String.intercalate "\n\n" tr.batchOutputs.toList else tr.lastOutput
    rt.upsertCodeResult {
      tabId := tr.tabId
      blockId := bid
      action := tr.action
      ok := if multi then tr.allOk else (!tr.lastTimedOut && tr.lastExitCode == 0)
      exitCode := if multi then (if tr.allOk then 0 else (if tr.lastFailCode != 0 then tr.lastFailCode.toNat else 1)) else tr.lastExitCode.toNat
      timedOut := if multi then tr.anyTimedOut else tr.lastTimedOut
      cancelled := false
      output := combinedOut
      lang := if multi then "tool_calls" else tr.lastLang
      path := tr.lastPath
      formattedReply := if replies.isEmpty then none else some replies
    }

  -- Only send auto-reply to AI when autoSubmit is enabled and there is non-empty output.
  if tr.autoSubmit then
    if let some autoComposite := autoComposite? then
      let mut replySubmitted := false
      if ← sendAutoReplyWithRateLimit rt tr.tabId autoComposite.toString then
        replySubmitted := true
        rt.addLog s!"Dispatched grouped replies ({tr.total} cmds) to prompt box [{tr.tabId}]" .success
      else
        rt.addLog s!"Failed to dispatch replies to [{tr.tabId}] (extension offline)" .warn
      if !replySubmitted then
        if !(← hasActiveOrQueuedCommandBatch rt tr.tabId) then
          schedulePromptQueueDrain rt tr.tabId
  rt.broadcastTaskUpdated
  rt.broadcastChatUpdated tr.tabId
  rt.bumpVersion

def formatTaskOutputReply (task : Task) (r : TaskResult) (rawCombined : String) : IO NonEmpty.String.NonEmptyString := do
  let truncatedForPrompt ← saveAndTruncateOutput task.langLabel rawCombined task.tabId
  return Common.formatExecutionReply task.langLabel r.exitCode r.timedOut truncatedForPrompt

def finishTask (rt : RuntimeState) (task : Task) (r : TaskResult) (newCwd? : Option String)
    (elapsedMs : Nat) : IO Unit := do
  rt.cancels.atomically (modify (·.filter (fun (tid, _) => tid != task.id)))
  let wasMarkedCancelled ← rt.cancelledTaskIds.atomically do
    let list ← get
    set (list.filter (· != task.id))
    return list.contains task.id
  let isCancelled := r.cancelled || wasMarkedCancelled
  let r' : TaskResult := { r with cancelled := isCancelled }

  if let some nextCwd := newCwd? then
    if r'.exitCode == 0 && !isCancelled then
      discard <| rt.modifyTab task.tabId fun cur => { cur with cwd := nextCwd }
      let curSettings ← rt.settings.atomically get
      let nextSettings ← patchAndSaveSettings rt.config curSettings { cwd := some nextCwd, defaultTimeout := none }
      rt.settings.atomically (set nextSettings)

  rt.currentTask.atomically (set (none : Option ActiveTaskDto))
  rt.queue.atomically (modify (complete · r'))

  let isOk := !isCancelled && !r'.timedOut && r'.exitCode == 0
  if isCancelled then
    rt.tasksFailed.modify (· + 1)
    discard <| rt.modifyTab task.tabId fun cur =>
      { cur with tasksFailed := cur.tasksFailed + 1, lastCommandFailed := true }
    rt.addLog s!"CANCELLED {task.langLabel.toUpper} after {elapsedMs}ms" .warn
  else if isOk then
    rt.tasksCompleted.modify (· + 1)
    discard <| rt.modifyTab task.tabId fun cur =>
      { cur with tasksCompleted := cur.tasksCompleted + 1, lastCommandFailed := false }
    rt.addLog s!"SUCCESS {task.langLabel.toUpper} in {elapsedMs}ms" .success
  else if r'.timedOut then
    rt.tasksFailed.modify (· + 1)
    discard <| rt.modifyTab task.tabId fun cur =>
      { cur with tasksFailed := cur.tasksFailed + 1, lastCommandFailed := true }
    rt.addLog s!"TIMEOUT {task.langLabel.toUpper} after {elapsedMs}ms" .warn
  else
    rt.tasksFailed.modify (· + 1)
    discard <| rt.modifyTab task.tabId fun cur =>
      { cur with tasksFailed := cur.tasksFailed + 1, lastCommandFailed := true }
    rt.addLog s!"EXIT {r'.exitCode} {task.langLabel.toUpper} in {elapsedMs}ms" .error

  let combinedOut := Common.combineStdoutStderr r'.stdout r'.stderr
  let rot ← rt.getLogRotation
  rt.logger.logExecution
    s!"RESULT [{task.tabId}] Exit {r'.exitCode} cancelled={isCancelled} in {elapsedMs}ms\n--- OUTPUT ---\n{combinedOut}\n--- END OUTPUT ---\n"
    rot
  rt.logger.logRawWs "EVENT" task.tabId s!"TASK_END: Exit {r'.exitCode} in {elapsedMs}ms" rot

  let truncatedForPrompt ← saveAndTruncateOutput task.langLabel combinedOut task.tabId
  let cleanOutput := Common.stripAnsi truncatedForPrompt
  let outcome : AiResponseParser.ExecuteOutcome :=
    if isCancelled then .cancelled cleanOutput
    else if r'.timedOut then .timedOut cleanOutput
    else if r'.exitCode != 0 then .failed r'.exitCode cleanOutput
    else .ok cleanOutput
  let reply := Common.formatExecutionReply task.langLabel r'.exitCode r'.timedOut truncatedForPrompt

  let failurePolicy ← rt.batchFailurePolicy.get
  -- Failure policy drops only the pending commands selected by the configured mode.
  let droppedTasks ←
    if isCancelled then
      rt.queue.atomically do
        let (q', dropped) := cancelBatchPendingWithTasks (← get) task.batchId
        set q'
        return dropped
    else if !isOk then
      rt.queue.atomically do
        let q ← get
        let (q', dropped) := match failurePolicy with
          | .continueAll => (q, #[])
          | .skipUnsafeScripts => cancelBatchScriptsWithTasks q task.batchId
          | .stopAll => cancelBatchPendingWithTasks q task.batchId
        set q'
        return dropped
    else
      pure #[]
  for dt in droppedTasks do
    rt.removeRunningBlock dt.blockId?

  let tr? ← updateBatchTracker rt task.batchId fun tr =>
    let nextCompleted := tr.completedCount + 1 + droppedTasks.size
    let fulfilledResult := AiResponseParser.FulfilledToolCommand.fromCommandAndResult
      task.cmd outcome (newCwd?.map System.FilePath.mk)
    let skippedResults := droppedTasks.map fun dropped =>
      AiResponseParser.FulfilledToolCommand.fromCommandAndResult dropped.cmd .skipped
    let nextCommandResults := tr.commandResults.push fulfilledResult ++ skippedResults
    let nextReplies := tr.replies.push reply.toString
    let nextOutputs :=
      if tr.total > 1 then
        tr.batchOutputs.push (s!"[{tr.completedCount + 1}/{tr.total}] {task.langLabel.toUpper} (exit {r'.exitCode})\n{combinedOut}".trimAscii.copy)
      else tr.batchOutputs
    { tr with
      completedCount := nextCompleted
      commandResults := nextCommandResults
      replies := nextReplies
      batchOutputs := nextOutputs
      allOk := tr.allOk && isOk
      anyTimedOut := tr.anyTimedOut || r'.timedOut
      lastFailCode := if !isOk then r'.exitCode else tr.lastFailCode
      cancelled := tr.cancelled || isCancelled
      lastLang := task.langLabel
      lastPath := task.displayPath
      lastOutput := combinedOut
      lastExitCode := r'.exitCode
      lastTimedOut := r'.timedOut }

  if let some tr := tr? then
    if tr.completedCount >= tr.total then
      finishBatch rt tr
    else
      rt.broadcastTaskUpdated
      rt.broadcastChatUpdated task.tabId
      rt.bumpVersion
  else
    rt.broadcastTaskUpdated
    rt.broadcastChatUpdated task.tabId
    rt.bumpVersion
  rt.notifyWorker

/-- Run one scheduled task to completion (sequential global execution: one task at a time). -/
def executeScheduledTask (rt : RuntimeState) (task : Task) : IO Unit := do
  let cancel ← Std.CancellationToken.new
  rt.cancels.atomically (modify ((task.id, cancel) :: ·))

  let tr? ← rt.batchTrackers.atomically do
    return ((← get).find? (·.1 == task.batchId)).map (·.2)
  let (idx, total) ← match tr? with
    | some tr => pure (tr.completedCount + 1, tr.total)
    | none =>
      rt.addLog s!"Missing BatchTracker for batchId={task.batchId} (taskId={task.id})" .error
      pure (1, 1)
  let startMs ← IO.monoMsNow

  rt.currentTask.atomically <| set (some ({
    taskId := task.id
    tabId := task.tabId
    lang := task.langLabel
    timeout := task.timeoutSec
    start := startMs / 1000
    idx := idx
    total := total
    tail := #[]
  } : ActiveTaskDto))
  rt.broadcastTaskUpdated
  rt.addLog s!"[{idx}/{total}] Executing {task.langLabel.toUpper}" .info
  let rot ← rt.getLogRotation
  rt.logger.logExecution s!"EXECUTE [{task.tabId}] ({idx}/{total}) {task.langLabel.toUpper}" rot
  rt.logger.logRawWs "EVENT" task.tabId s!"TASK_START ({idx}/{total}): {task.langLabel.toUpper}" rot
  rt.sendStatusRunning task.tabId task.langLabel task.timeoutSec

  let cwd := match ← rt.getTab? task.tabId with
    | some t => t.cwd
    | none => rt.config.workspaceRoot

  let pushChunk (prefixTag chunk : String) : IO Unit := do
    rt.currentTask.atomically do
      if let some ct ← get then
        set (some { ct with tail := appendTailLines ct.tail prefixTag chunk })
    rt.broadcastTaskUpdated
    rt.bumpVersion

  let (r, newCwd?) ← runTask task cwd cancel
    (some (pushChunk ""))
    (some (pushChunk "[e]"))
  let elapsedMs := (← IO.monoMsNow) - startMs
  finishTask rt task r newCwd? elapsedMs

/-- Background worker: schedules and runs tasks sequentially, blocking on `rt.wake` when idle. -/
partial def workerLoop (rt : RuntimeState) : IO Unit := do
  while true do
    if ← rt.shutdown.get then return
    let scheduled? ← rt.queue.atomically do
      let (q, task?) := schedule (← get)
      set q
      return task?
    match scheduled? with
    | none =>
      discard <| rt.wake.recv
    | some task =>
      executeScheduledTask rt task

end Server
