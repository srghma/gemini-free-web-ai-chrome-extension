import Std.Sync.CancellationToken
import Std.Async
import AiResponseParser.KnownCodeLanguages.Types
import AiResponseParser.KnownCodeLanguages.FromFence

namespace Common

open Std Async
open AiResponseParser.KnownCodeLanguages

/-- A cancellation token shared between the scheduler and a running task. -/
abbrev CancelToken := Std.CancellationToken

/-- Result of executing a subprocess or filesystem operation. -/
structure ExecResult where
  exitCode : UInt32
  timedOut : Bool
  cancelled : Bool
  stdout : String
  stderr : String
  deriving Repr, Inhabited

/-- Normalize file content: CRLF -> LF, trim trailing whitespace, ensure single trailing newline. -/
def normalizeFileContent (s : String.Slice) : String :=
  (s.replace "\r\n" "\n").trimAsciiEnd.toString ++ "\n"

def expandHome (raw : String) : IO String := do
  if raw == "~" then
    return (← IO.getEnv "HOME").getD "~"
  else if raw.startsWith "~/" then
    let home := (← IO.getEnv "HOME").getD "~"
    return home ++ "/" ++ (raw.drop 2).toString
  else
    return raw

private def stripOuterQuotes (s : String) : String :=
  let t := s.trimAscii.toString
  if t.length >= 2 then
    if (t.startsWith "\"" && t.endsWith "\"") || (t.startsWith "'" && t.endsWith "'") then
      ((t.drop 1).dropEnd 1).toString
    else t
  else t

/-- Resolve a path relative to `cwd`, expanding leading `~` and stripping outer quotes. -/
def resolvePath (cwd : System.FilePath) (raw : String) : IO System.FilePath := do
  let cleaned := stripOuterQuotes raw
  let expanded ← expandHome cleaned
  let fp : System.FilePath := ⟨expanded⟩
  if fp.isAbsolute then return fp else return cwd / fp

/-- Environment tweaks applied to spawned children. -/
def childEnv : IO (Array (String × Option String)) := do
  let curPath := (← IO.getEnv "PATH").getD ""
  let parts := curPath.splitOn ":" |>.filter (· != "")
  let path := ":".intercalate parts
  return #[("PATH", some path),
           ("LEAN_NUM_THREADS", some "3"),
           ("OMP_NUM_THREADS", some "3"),
           ("GEMINI_BRIDGE", some "1")]

/-- Inject `os, sys, Path` and optional `ailib` prelude after leading docstrings/comments/`from __future__`. -/
def injectPythonPrelude (code : String) : String :=
  let lines := (code.replace "\r\n" "\n").splitOn "\n"
  let rec go (rest : List String) (inDoc : Bool) (delim : String) (acc : List String) :
      List String × List String :=
    match rest with
    | [] => (acc.reverse, [])
    | l :: ls =>
      let t := l.trimAscii.toString
      if inDoc then
        if (t.splitOn delim).length > 1 then
          go ls false "" (l :: acc)
        else
          go ls true delim (l :: acc)
      else if t.isEmpty || t.startsWith "#" || t.startsWith "from __future__ import" then
        go ls false "" (l :: acc)
      else if t.startsWith "\"\"\"" || t.startsWith "'''" then
        let d := if t.startsWith "\"\"\"" then "\"\"\"" else "'''"
        if (t.splitOn d).length < 3 then
          go ls true d (l :: acc)
        else
          go ls false "" (l :: acc)
      else
        (acc.reverse, l :: ls)
  let (hdr, body) := go lines false "" []
  let prelude := "import os, sys\nfrom pathlib import Path\ntry:\n    import ailib\nexcept ImportError:\n    pass"
  String.intercalate "\n" (hdr ++ [prelude] ++ body)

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

private inductive WaitOutcome where
  | exited (res : Except IO.Error UInt32)
  | timedOut
  | cancelled

private def taskSelector {α : Type} (t : AsyncTask α) :
    Std.Async.Selector (Except IO.Error α) :=
  { tryFn := do
      if ← IO.hasFinished t then
        return some t.get
      else
        return none
    registerFn := fun waiter => do
      discard <| BaseIO.chainTask t fun res =>
        waiter.race (pure ()) (fun p => p.resolve (.ok res))
    unregisterFn := pure () }

/--
Run one process without polling.
Spawns in a new session (`setsid := true`) so timeout/cancellation kills the entire
process group, closing pipes immediately and capturing all output produced so far.
-/
def runProcess (exe : String) (args : Array String) (cwd : String)
    (timeoutMs : Nat) (cancelToken? : Option CancelToken := none)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO ExecResult := do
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
    setsid := true
  }
  -- Blocking OS I/O and waitpid MUST run on dedicated threads so Lean's pool is never starved.
  let outTask ← IO.asTask (prio := .dedicated) (pump child.stdout stdoutRef onOut)
  let errTask ← IO.asTask (prio := .dedicated) (pump child.stderr stderrRef onErr)
  let waitTask ← IO.asTask (prio := .dedicated) child.wait
  let outcome ← Async.block do
    let mut sels : Array (Selectable WaitOutcome) := #[
      .case (taskSelector waitTask) (fun res => pure (.exited res))
    ]
    if let some tok := cancelToken? then
      sels := sels.push (.case tok.selector (fun _ => pure .cancelled))
    if timeoutMs > 0 then
      let sleepSel ← Selector.sleep (.ofNat timeoutMs)
      sels := sels.push (.case sleepSel (fun _ => pure .timedOut))
    Selectable.one sels
  match outcome with
  | .exited (.ok code) =>
    let _ ← IO.wait outTask
    let _ ← IO.wait errTask
    return {
      exitCode := code
      timedOut := false
      cancelled := false
      stdout := ← stdoutRef.get
      stderr := ← stderrRef.get
    }
  | .exited (.error err) =>
    let _ ← IO.wait outTask
    let _ ← IO.wait errTask
    throw err
  | .cancelled =>
    child.kill (force := true)
    let code ← IO.ofExcept (← IO.wait waitTask)
    let _ ← IO.wait outTask
    let _ ← IO.wait errTask
    return {
      exitCode := code
      timedOut := false
      cancelled := true
      stdout := ← stdoutRef.get
      stderr := ← stderrRef.get
    }
  | .timedOut =>
    child.kill (force := true)
    let _ ← IO.ofExcept (← IO.wait waitTask)
    let _ ← IO.wait outTask
    let _ ← IO.wait errTask
    return {
      exitCode := 124
      timedOut := true
      cancelled := false
      stdout := ← stdoutRef.get
      stderr := ← stderrRef.get
    }

/-- Run code for a typed `ExecutableByServerCodeLang` via a temp script file. -/
def runCodeForLang (lang : ExecutableByServerCodeLang) (code cwd : String) (timeoutMs : Nat)
    (cancelToken? : Option CancelToken := none)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO ExecResult := do
  let (ext, effectiveCode, mkCmd) := match lang with
    | .python =>
      (".py", injectPythonPrelude code, fun p => ("python3", #[p]))
    | .node =>
      (".js", code, fun p => ("node", #[p]))
    | .javascript =>
      (".js", code, fun p => ("bun", #["run", p]))
    | .typescript | .bun =>
      (".ts", code, fun p => ("bun", #["run", p]))
    | .sh =>
      (".sh", code, fun p => ("sh", #[p]))
    | .zsh =>
      (".zsh", code, fun p => ("zsh", #[p]))
    | .bash =>
      (".sh", code, fun p => ("bash", #[p]))
  let pid ← IO.Process.getPID
  let ns ← IO.monoNanosNow
  let tmpPath : System.FilePath := s!"/tmp/gemini_bridge_{pid}_{ns}{ext}"
  IO.FS.writeFile tmpPath effectiveCode
  try
    let (exe, args) := mkCmd tmpPath.toString
    runProcess exe args cwd timeoutMs cancelToken? onOut onErr
  finally
    try
      IO.FS.removeFile tmpPath
    catch _ => pure ()

/-- Run code for a language tag string (`python`, `node`, `bun`/`ts`/`js`, `sh`, `zsh`, `bash`). -/
def runCode (lang code cwd : String) (timeoutMs : Nat)
    (cancelToken? : Option CancelToken := none)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO ExecResult :=
  let parsed := (ExecutableByServerCodeLang.fromFenceTag? lang.toSlice).getD .bash
  runCodeForLang parsed code cwd timeoutMs cancelToken? onOut onErr

/-- Execute `cd` relative to `cwd`. -/
def execCd (cwd : System.FilePath) (target : String) : IO (Except String System.FilePath) := do
  let resolved ← resolvePath cwd target
  if !(← resolved.pathExists) then
    return .error s!"Directory does not exist: {target}"
  if !(← resolved.isDir) then
    return .error s!"Target is not a directory: {target}"
  return .ok resolved

/-- Execute `writeFile` relative to `cwd` with normalized newlines. -/
def execWriteFile (cwd : System.FilePath) (path content : String) : IO ExecResult := do
  try
    let resolved ← resolvePath cwd path
    if (← resolved.pathExists) && (← resolved.isDir) then
      return { exitCode := 1, timedOut := false, cancelled := false,
               stdout := "", stderr := s!"Target path is a directory: {resolved}" }
    let normalized := normalizeFileContent content
    let sizeBytes := normalized.toUTF8.size
    let mut action := "CREATE"
    if ← resolved.pathExists then
      let existing := (← IO.FS.readFile resolved).replace "\r\n" "\n"
      if existing == normalized then
        return { exitCode := 0, timedOut := false, cancelled := false,
                 stdout := s!"UNCHANGED: {resolved} ({sizeBytes} B)", stderr := "" }
      action := "UPDATE"
    if let some parent := resolved.parent then
      IO.FS.createDirAll parent
    IO.FS.writeFile resolved normalized
    return { exitCode := 0, timedOut := false, cancelled := false,
             stdout := s!"{action}: {resolved} ({sizeBytes} B)", stderr := "" }
  catch e =>
    return { exitCode := 1, timedOut := false, cancelled := false,
             stdout := "", stderr := toString e }

/-- Execute `deleteFile` relative to `cwd`. -/
def execDeleteFile (cwd : System.FilePath) (path : String) : IO ExecResult := do
  try
    let resolved ← resolvePath cwd path
    if !(← resolved.pathExists) then
      return { exitCode := 0, timedOut := false, cancelled := false,
               stdout := s!"MISSING: {resolved}", stderr := "" }
    if ← resolved.isDir then
      return { exitCode := 1, timedOut := false, cancelled := false,
               stdout := "", stderr := s!"Target path is a directory: {resolved}" }
    IO.FS.removeFile resolved
    return { exitCode := 0, timedOut := false, cancelled := false,
             stdout := s!"DELETED: {resolved}", stderr := "" }
  catch e =>
    return { exitCode := 1, timedOut := false, cancelled := false,
             stdout := "", stderr := toString e }

end Common
