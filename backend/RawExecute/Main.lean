import AiResponseParser

open System IO
open AiResponseParser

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

def resolveRel (cwd : FilePath) (rel : String) : FilePath :=
  let p : FilePath := rel
  if p.isAbsolute then p else cwd / p

def execCommand (cmd : Command) (cwdRef : IO.Ref FilePath) (dryRun quiet : Bool) : IO UInt32 := do
  let cwd ← cwdRef.get
  match cmd with
  | .cd path =>
    let target := resolveRel cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] CD {target}"
      cwdRef.set target
      return 0
    if !(← target.isDir) then
      IO.eprintln s!"CD failed: not a directory: {target}"
      return 1
    cwdRef.set target
    if !quiet then IO.println s!"CD {target}"
    return 0
  | .write path code _ =>
    let target := resolveRel cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] WRITE {target}"
      return 0
    if let some parent := target.parent then
      IO.FS.createDirAll parent
    let content := if (toString code).endsWith "\n" then (toString code) else (toString code) ++ "\n"
    IO.FS.writeFile target content
    if !quiet then IO.println s!"WRITE {target}"
    return 0
  | .delete path =>
    let target := resolveRel cwd (toString path)
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] DELETE {target}"
      return 0
    if (← target.pathExists) then
      IO.FS.removeFile target
    if !quiet then IO.println s!"DELETE {target}"
    return 0
  | .execute lang code _timeout =>
    let langStr := toString lang
    if dryRun then
      if !quiet then IO.println s!"[DRY-RUN] EXECUTE {langStr}"
      return 0
    let (exe, args) := match langStr with
      | "python" => ("python3", #["-c", (toString code)])
      | "javascript" | "js" => ("node", #["-e", (toString code)])
      | "typescript" | "ts" => ("bun", #["-e", (toString code)])
      | _ => ("bash", #["-c", (toString code)])
    let out ← IO.Process.output {
      cmd := exe
      args := args
      cwd := some cwd
    }
    if !out.stdout.isEmpty then IO.print out.stdout
    if !out.stderr.isEmpty then IO.eprint out.stderr
    return out.exitCode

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
