import Server.Task
import Common.Exec

namespace Server

/-- A cancellation token shared between the scheduler and a running task. -/
abbrev CancelToken := Common.CancelToken

private def toTaskResult (taskId : Nat) (r : Common.ExecResult) : TaskResult :=
  { taskId := taskId
    exitCode := r.exitCode
    timedOut := r.timedOut
    cancelled := r.cancelled
    stdout := r.stdout
    stderr := r.stderr }

/-- Run one process via `Common.runProcess`. -/
def runProcess (exe : String) (args : Array String) (cwd : String)
    (timeoutMs : Nat) (cancelToken : CancelToken)
    (onOut : Option (String → IO Unit) := none) : IO TaskResult := do
  let r ← Common.runProcess exe args cwd timeoutMs (some cancelToken) onOut none
  return toTaskResult 0 r

/-- Execute a task in `cwd`, honoring its timeout and cancellation token. -/
def runTask (task : Task) (cwd : String) (cancelToken : CancelToken)
    (onOut : Option (String → IO Unit) := none) : IO TaskResult := do
  match task.kind with
  | .execute lang code timeoutSec =>
    let r ← Common.runCode lang code cwd (timeoutSec * 1000) (some cancelToken) onOut none
    return toTaskResult task.id r
  | .writeFile path content =>
    let r ← Common.execWriteFile cwd path content
    return toTaskResult task.id r
  | .deleteFile path =>
    let r ← Common.execDeleteFile cwd path
    return toTaskResult task.id r
  | .cd path =>
    match ← Common.execCd cwd path with
    | .ok resolved =>
      return { taskId := task.id, exitCode := 0, timedOut := false, cancelled := false,
               stdout := resolved.toString, stderr := "" }
    | .error msg =>
      return { taskId := task.id, exitCode := 1, timedOut := false, cancelled := false,
               stdout := "", stderr := msg }

end Server
