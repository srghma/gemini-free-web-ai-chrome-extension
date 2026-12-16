import AiResponseParser
import Common.Exec

open System IO
open AiResponseParser
open Common

structure CliArgs where
  file : Option String := none
  text : Option String := none
  useStdin : Bool := false
  dir : Option String := none
  dryRun : Bool := false
  quiet : Bool := false
  stopOnError : Bool := false
  showHelp : Bool := false

def parseArgs (args : List String) : Except String CliArgs :=
  let rec go (rest : List String) (acc : CliArgs) : Except String CliArgs :=
    match rest with
    | [] => .ok acc
    | "-h" :: _ | "--help" :: _ => .ok { acc with showHelp := true }
    | "-t" :: v :: xs | "--text" :: v :: xs => go xs { acc with text := some v }
    | "--stdin" :: xs => go xs { acc with useStdin := true }
    | "-C" :: v :: xs | "--dir" :: v :: xs => go xs { acc with dir := some v }
    | "-n" :: xs | "--dry-run" :: xs => go xs { acc with dryRun := true }
    | "-q" :: xs | "--quiet" :: xs => go xs { acc with quiet := true }
    | "--stop-on-error" :: xs => go xs { acc with stopOnError := true }
    | arg :: xs =>
      if arg.startsWith "--text=" then
        go xs { acc with text := some (arg.drop 7).toString }
      else if arg.startsWith "--dir=" then
        go xs { acc with dir := some (arg.drop 6).toString }
      else if arg.startsWith "-" then
        .error s!"Unknown option: {arg}"
      else
        go xs { acc with file := some arg }
  go args {}

def printUsage : IO Unit := do
  IO.println "Usage: raw-execute [<markdown-file> | --text <str>] [options]"
  IO.println "Options:"
  IO.println "  -t, --text <string>   Pass input inline"
  IO.println "  --stdin               Read from stdin"
  IO.println "  -C, --dir <path>      Working directory (default: current dir)"
  IO.println "  -n, --dry-run         Parse and print commands without executing"
  IO.println "  -q, --quiet           Suppress informational output"
  IO.println "  --stop-on-error       Stop on first failed command"
  IO.println "  -h, --help            Show this help"

def execCommand (cmd : Command) (cwdRef : IO.Ref FilePath) (dryRun quiet : Bool) : IO UInt32 := do
  let cwd ← cwdRef.get
  match cmd with
  | .cd path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] CD {target}"
      cwdRef.set target
      return 0
    match ← execCd cwd (toString path) with
    | .ok resolved =>
      cwdRef.set resolved
      if !quiet then IO.println s!"CD {resolved}"
      return 0
    | .error msg =>
      IO.eprintln s!"CD failed: {msg}"
      return 1
  | .write path code _ =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] WRITE {target}"
      return 0
    let res ← execWriteFile cwd (toString path) (toString code)
    if !quiet && !res.stdout.isEmpty then IO.println res.stdout
    if !res.stderr.isEmpty then IO.eprintln res.stderr
    return res.exitCode
  | .delete path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] DELETE {target}"
      return 0
    let res ← execDeleteFile cwd (toString path)
    if !quiet && !res.stdout.isEmpty then IO.println res.stdout
    if !res.stderr.isEmpty then IO.eprintln res.stderr
    return res.exitCode
  | .execute lang code timeout =>
    let langStr := toString lang
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] EXECUTE {langStr}"
      return 0
    let res ← runCode langStr (toString code) cwd.toString (timeout.minutes * 60 * 1000)
      none (some IO.print) (some IO.eprint)
    return res.exitCode

def main (args : List String) : IO UInt32 := do
  let cli ← match parseArgs args with
    | .ok c => pure c
    | .error err =>
      IO.eprintln err
      return 2
  if cli.showHelp then
    printUsage
    return 0
  let input ← match cli.text, cli.file with
    | some t, _ => pure t
    | none, some f => IO.FS.readFile f
    | none, none => (← IO.getStdin).readToEnd
  let initCwd : FilePath ← match cli.dir with
    | some d => pure d
    | none => IO.currentDir
  let cwdRef ← IO.mkRef initCwd
  let parsed := parseResponse input
  let mut lastExit : UInt32 := 0
  for item in parsed do
    match item with
    | .error err =>
      IO.eprintln s!"Parse error: {repr err}"
      lastExit := 1
      if cli.stopOnError then return 1
    | .ok seg =>
      match seg with
      | .command cmd =>
        let rc ← execCommand cmd cwdRef cli.dryRun cli.quiet
        if rc != 0 then
          lastExit := rc
          if cli.stopOnError then return rc
      | .toolCalls cmds =>
        for tc in cmds do
          match tc with
          | .inl (.core cmd) =>
            let rc ← execCommand cmd cwdRef cli.dryRun cli.quiet
            if rc != 0 then
              lastExit := rc
              if cli.stopOnError then return rc
          | .inl (.ailib _) => pure ()
          | .inr _ => pure ()
      | _ => pure ()
  return lastExit
