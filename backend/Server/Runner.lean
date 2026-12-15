import Server.Task

namespace Server

/-- A cancellation flag shared between the scheduler and a running task. -/
abbrev CancelRef := IO.Ref Bool

/-- Environment tweaks applied to spawned children. -/
def childEnv : IO (Array (String × Option String)) := do
  let curPath := (← IO.getEnv "PATH").getD ""
  let parts := curPath.splitOn ":" |>.filter (· != "")
  let path := ":".intercalate parts
  return #[("PATH", some path),
           ("LEAN_NUM_THREADS", some "3"),
           ("OMP_NUM_THREADS", some "3"),
           ("GEMINI_BRIDGE", some "1")]

/-- Read a piped handle to EOF, appending decoded text to `buf` and invoking `onChunk`. -/
private partial def pump (h : IO.FS.Handle) (buf : IO.Ref String)
    (onChunk : Option (String → IO Unit)) : IO Unit := do
  let bytes ← h.read 4096
  if bytes.isEmpty then return
  let text := match String.fromUTF8? bytes with
    | some s => s
    | none => String.fromUTF8Lossy bytes
  buf.modify (· ++ text)
  if let some f := onChunk then f text
  pump h buf onChunk

/-- Poll a child until it exits, times out, or is cancelled. -/
private partial def waitChild {cfg : IO.Process.StdioConfig}
    (child : IO.Process.Child cfg) (startMs : Nat)
    (timeoutMs : Nat) (cancelRef : CancelRef) : IO (Option UInt32 × Bool × Bool) := do
  if let some code ← child.tryWait then
    return (some code, false, false)
  let now ← IO.monoMsNow
  let cancelled ← cancelRef.get
  if cancelled then
    child.kill (force := true)
    return (none, false, true)
  if timeoutMs > 0 && now - startMs >= timeoutMs then
    child.kill (force := true)
    return (none, true, false)
  IO.sleep 25
  waitChild child startMs timeoutMs cancelRef

/--
Run one process. Captures stdout/stderr into refs, honors timeout and an external
cancellation flag. On timeout or cancel, the child is killed; whatever output was
captured so far is still returned (with `timedOut`/`cancelled` set).
-/
def runProcess (exe : String) (args : Array String) (cwd : String)
    (timeoutMs : Nat) (cancelRef : CancelRef)
    (onOut : Option (String → IO Unit) := none) : IO TaskResult := do
  let stdoutRef ← IO.mkRef ""
  let stderrRef ← IO.mkRef ""
  let child ← IO.Process.spawn {
    cmd := exe
    args := args
    cwd := some cwd
    stdin := .null
    stdout := .piped
    stderr := .piped
    env := ← childEnv
  }
  let outTask ← IO.asTask (pump child.stdout stdoutRef onOut)
  let errTask ← IO.asTask (pump child.stderr stderrRef none)
  let startMs ← IO.monoMsNow
  let (exitOpt, timedOut, cancelled) ← waitChild child startMs timeoutMs cancelRef
  let exitCode ← match exitOpt with
    | some c => pure c
    | none => child.wait
  IO.sleep 20
  let _ ← IO.wait outTask
  let _ ← IO.wait errTask
  return {
    taskId := 0
    exitCode := exitCode
    timedOut := timedOut
    cancelled := cancelled
    stdout := ← stdoutRef.get
    stderr := ← stderrRef.get
  }

/-- Map an execute language to (exe, args). -/
private def execCommand (lang code : String) : String × Array String :=
  match lang with
  | "python" => ("python3", #["-c", code])
  | "javascript" | "js" => ("node", #["-e", code])
  | "typescript" | "ts" | "bun" => ("bun", #["-e", code])
  | _ => ("bash", #["-c", code])

/-- Execute a task in `cwd`, honoring its timeout and the cancellation flag. -/
def runTask (task : Task) (cwd : String) (cancelRef : CancelRef)
    (onOut : Option (String → IO Unit) := none) : IO TaskResult := do
  match task.kind with
  | .execute lang code timeoutSec =>
    let (exe, args) := execCommand lang code
    let r ← runProcess exe args cwd (timeoutSec * 1000) cancelRef onOut
    return { r with taskId := task.id }
  | .writeFile path content =>
    try
      let target : System.FilePath := if (path : System.FilePath).isAbsolute then path else cwd / path
      if let some parent := target.parent then IO.FS.createDirAll parent
      IO.FS.writeFile target content
      return { taskId := task.id, exitCode := 0, timedOut := false, cancelled := false,
               stdout := s!"WRITE {target}", stderr := "" }
    catch e =>
      return { taskId := task.id, exitCode := 1, timedOut := false, cancelled := false,
               stdout := "", stderr := toString e }
  | .deleteFile path =>
    try
      let target : System.FilePath := if (path : System.FilePath).isAbsolute then path else cwd / path
      if ← target.pathExists then IO.FS.removeFile target
      return { taskId := task.id, exitCode := 0, timedOut := false, cancelled := false,
               stdout := s!"DELETE {target}", stderr := "" }
    catch e =>
      return { taskId := task.id, exitCode := 1, timedOut := false, cancelled := false,
               stdout := "", stderr := toString e }
  | .cd _ =>
    return { taskId := task.id, exitCode := 0, timedOut := false, cancelled := false,
             stdout := "", stderr := "" }

end Server
