import AiResponseParser
import Common.Exec

namespace Common

open AiResponseParser
open AiResponseParser.KnownCodeLanguages

/-- Canonical item extracted from `AiResponseParser.parseResponse`. -/
inductive ExtractedItem where
  | command (cmd : ToolCommand)
  | unsupportedTool (err : UnsupportedToolCommand)
  | parseError (err : ErroredSegment)
  deriving BEq

/-- Extract executable commands, unsupported tool errors, and parse errors in document order. -/
def extractExecutableItems (res : ParseResult) : List ExtractedItem :=
  res.flatMap fun
    | .error err => [.parseError err]
    | .ok (.command cmd) => [.command (.core cmd)]
    | .ok (.toolCalls cmds) =>
      cmds.toList.map fun
        | .ok tc => .command tc
        | .error err => .unsupportedTool err
    | .ok _ => []

/-- Human-readable label for a `ToolCommand` (`python`, `write`, `cd`, `delete`, etc.). -/
def toolCommandLabel : ToolCommand → String
  | .core (.execute lang _ _) => toString lang
  | .core (.write _ _ _) => "write"
  | .core (.cd _) => "cd"
  | .core (.delete _) => "delete"
  | .ailib cmd =>
    match cmd with
    | .rm _ => "delete"
    | .writeNewFile .. => "write"
    | .run .. => "bash"
    | _ => "ailib"

/-- Timeout in seconds for a `ToolCommand` (used for progress display). -/
def toolCommandTimeoutSec : ToolCommand → Nat
  | .core (.execute _ _ timeout) => timeout.minutes * 60
  | .ailib (.run _ timeoutSec ..) => timeoutSec
  | .ailib (.leanBeamEnsure _ timeoutSec) => timeoutSec
  | .ailib (.leanLsp _ _ _ timeoutSec) => timeoutSec
  | .ailib (.groqAgent _ _ _ _ timeoutSec) => timeoutSec
  | _ => 60

/-- Target file/dir path if applicable. -/
def toolCommandPath : ToolCommand → String
  | .core (.write p ..) => toString p
  | .core (.cd p) => toString p
  | .core (.delete p) => toString p
  | .ailib (.rm p) => toString p
  | .ailib (.writeNewFile p ..) => toString p
  | _ => ""

/-- Execute a typed `AiResponseParser.Command` against `cwd`, returning `(ExecResult, newCwd?)`. -/
def runCommand (cmd : AiResponseParser.Command) (cwd : System.FilePath)
    (cancelToken? : Option CancelToken := none) (dryRun : Bool := false)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath) := do
  match cmd with
  | .cd path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] CD {target}", stderr := "" }, some target)
    match ← execCd cwd (toString path) with
    | .ok resolved =>
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"CD {resolved}", stderr := "" }, some resolved)
    | .error msg =>
      return ({ exitCode := 1, timedOut := false, cancelled := false,
                stdout := "", stderr := s!"CD failed: {msg}" }, none)
  | .write path code _ =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] WRITE {target}", stderr := "" }, none)
    let r ← execWriteFile cwd (toString path) (toString code)
    return (r, none)
  | .delete path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] DELETE {target}", stderr := "" }, none)
    let r ← execDeleteFile cwd (toString path)
    return (r, none)
  | .execute lang code timeout =>
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] EXECUTE {lang}", stderr := "" }, none)
    let r ← runCodeForLang lang (toString code) cwd.toString (timeout.minutes * 60 * 1000)
      cancelToken? onOut onErr
    return (r, none)

/-- Execute a `ToolCommand` (`.core` or `.ailib`) against `cwd`, returning `(ExecResult, newCwd?)`. -/
def runToolCommand (tc : ToolCommand) (cwd : System.FilePath)
    (cancelToken? : Option CancelToken := none) (dryRun : Bool := false)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath) := do
  match tc with
  | .core cmd => runCommand cmd cwd cancelToken? dryRun onOut onErr
  | .ailib (.rm path) =>
    if dryRun then
      let target ← resolvePath cwd (toString path)
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] DELETE {target}", stderr := "" }, none)
    let r ← execDeleteFile cwd (toString path)
    return (r, none)
  | .ailib (.writeNewFile path content skipIfExists) =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] WRITE {target}", stderr := "" }, none)
    if skipIfExists && (← target.pathExists) then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"SKIPPED (exists): {target}", stderr := "" }, none)
    let r ← execWriteFile cwd (toString path) content
    return (r, none)
  | .ailib (.run cmdStr timeoutSec _ _ _) =>
    if dryRun then
      return ({ exitCode := 0, timedOut := false, cancelled := false,
                stdout := s!"[DRY-RUN] RUN {cmdStr.toString}", stderr := "" }, none)
    let r ← runCodeForLang .bash cmdStr.toString cwd.toString (timeoutSec * 1000) cancelToken? onOut onErr
    return (r, none)
  | .ailib other =>
    return ({ exitCode := 1, timedOut := false, cancelled := false,
              stdout := "", stderr := s!"Unsupported ailib tool in lean executor: {repr other}" }, none)

end Common
