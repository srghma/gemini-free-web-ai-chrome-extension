module

public import Server.Task
public import Common.CommandExec

@[expose] public section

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
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO TaskResult := do
  let r ← Common.runProcess exe args cwd timeoutMs (some cancelToken) onOut onErr
  return toTaskResult 0 r

/-- Execute a `Task` in `cwd`, returning `(TaskResult, newCwd?)`. -/
def runTask (task : Task) (cwd : String) (cancelToken : CancelToken)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (TaskResult × Option String) := do
  let (r, newCwd?) ← Common.runToolCommand task.cmd ⟨cwd⟩ (some cancelToken) false onOut onErr
  return (toTaskResult task.id r, newCwd?.map (·.toString))

end Server
