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
private def finishTask (rt : RuntimeState) (r : TaskResult) (batchId : Nat) : IO Unit := do
  rt.queue.atomically do
    set (complete (← get) r)
  rt.results.atomically do
    set ((r.taskId, r) :: (← get))
  if r.exitCode != 0 && !r.cancelled then
    onFailure rt r.taskId batchId
  rt.wake.notify

/-- Spawn the actual execution of one scheduled task. -/
private def launch (rt : RuntimeState) (task : Task) : IO Unit := do
  let cancel ← IO.mkRef false
  rt.cancels.atomically do
    set ((task.id, cancel) :: (← get))
  let cwd ← rt.cwd.atomically (return (← get))
  let cwdStr := (cwd : System.FilePath).toString
  let _ ← IO.asTask (show IO Unit from do
    let r ← runTask task cwdStr cancel
    finishTask rt r task.batchId)
  pure ()

/-- One iteration: schedule ready tasks, launch them, or wait for a wake-up. -/
private def tick (rt : RuntimeState) : IO Unit := do
  let launched ← rt.queue.atomically do
    let (q, launched) := schedule (← get)
    set q
    return launched
  if launched.isEmpty then
    IO.sleep (10 : UInt32)
    pure ()
  else
    for t in launched do
      launch rt t

/-- Background worker: schedules and runs tasks until shutdown. -/
partial def workerLoop (rt : RuntimeState) : IO Unit := do
  while true do
    if ← rt.shutdown.get then return
    tick rt

end Server
