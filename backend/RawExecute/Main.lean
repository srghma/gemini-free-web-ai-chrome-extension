module

public import AiResponseParser
public import Common
public import Server.Settings

@[expose] public section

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

def isStreamedCommand : ToolCommand → Bool
  | .core (.execute ..) => true
  | .ailib (.run ..) => true
  | _ => false

def main (args : List String) : IO UInt32 := do
  let cli ← match parseArgs args with
    | .ok c => pure c
    | .error err =>
      IO.eprintln err
      return 2
  if cli.showHelp then
    printUsage
    return 0
  let serverCli ← IO.ofExcept (Server.parseCli [])
  let serverConfig ← Server.resolveConfig serverCli
  let settings ← Server.loadSettings serverConfig
  let input ← match cli.text, cli.file with
    | some t, _ => pure t
    | none, some f => IO.FS.readFile f
    | none, none => (← IO.getStdin).readToEnd
  let initCwd : FilePath ← match cli.dir with
    | some d => pure d
    | none => IO.currentDir
  let cwdRef ← IO.mkRef initCwd
  let items := extractExecutableItems (parseResponseWithDefault settings.defaultTimeout input)
  let mut lastExit : UInt32 := 0
  for item in items do
    match item with
    | .parseError err =>
      IO.eprintln s!"Parse error: {formatErroredSegment settings.defaultTimeout err}"
      lastExit := 1
      if cli.stopOnError then return 1
    | .unsupportedTool err =>
      IO.eprintln s!"Unsupported tool: {err.name.copy} ({err.reason})" 
    | .command tc =>
      let cwd ← cwdRef.get
      let streamed := isStreamedCommand tc && !cli.dryRun
      let onOut := if streamed then some IO.print else none
      let onErr := if streamed then some IO.eprint else none
      let (res, newCwd?) ← runToolCommand tc cwd none cli.dryRun onOut onErr
      if let some nextCwd := newCwd? then
        cwdRef.set nextCwd
      if !streamed then
        if !cli.quiet && !res.stdout.isEmpty then IO.println res.stdout
        if !res.stderr.isEmpty then IO.eprintln res.stderr
      if res.exitCode != 0 then
        lastExit := res.exitCode
        if cli.stopOnError then return res.exitCode
  return lastExit
