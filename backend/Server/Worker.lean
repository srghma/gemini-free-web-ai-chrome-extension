import Server.State
import Server.Queue
import Server.Runner

namespace Server

/-- A failed mutating task: cancel remaining tasks in the same batch if stopOnError. -/
private def onFailure (rt : RuntimeState) (_taskId batchId : Nat) : IO Unit := do
  if rt.stopOnError then
    rt.queue.atomically do
      set (cancelBatchPending (← get) batchId)

/-- Called when a launched task finishes: record result, free slot, wake scheduler. -/
private def finishTask (rt : RuntimeState) (task : Task) (r : TaskResult) : IO Unit := do
  rt.cancels.atomically do
    set ((← get).filter (fun (tid, _) => tid != task.id))
  if let .cd _ := task.kind then
    if r.exitCode == 0 && !r.stdout.isEmpty then
      rt.cwd.atomically (set r.stdout)
  rt.queue.atomically do
    set (complete (← get) r)
  rt.results.atomically do
    set ((r.taskId, r) :: (← get))
  if r.exitCode != 0 && !r.cancelled then
    onFailure rt r.taskId task.batchId
  rt.notifyWorker

/-- Spawn the actual execution of one scheduled task on a dedicated OS thread. -/
private def launch (rt : RuntimeState) (task : Task) : IO Unit := do
  let cancel ← Std.CancellationToken.new
  rt.cancels.atomically do
    set ((task.id, cancel) :: (← get))
  let cwd ← rt.cwd.atomically (return (← get))
  let _ ← IO.asTask (prio := .dedicated) (show IO Unit from do
    let r ← runTask task cwd cancel
    finishTask rt task r)
  pure ()

/-- Background worker: schedules and runs tasks, blocking on `rt.wake` when idle. -/
partial def workerLoop (rt : RuntimeState) : IO Unit := do
  while true do
    if ← rt.shutdown.get then return
    let launched ← rt.queue.atomically do
      let (q, launched) := schedule (← get)
      set q
      return launched
    if launched.isEmpty then
      discard <| rt.wake.recv
    else
      for t in launched do
        launch rt t

end Server
