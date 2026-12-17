import Common.Exec
import LeanTea.Net.SafePath

namespace Server

/-- CLI options accepted by the `server` executable. -/
structure CliArgs where
  host : String := "127.0.0.1"
  port : Nat := 5173
  stateDir : Option String := none
  workspaceRoot : Option String := none
  staticDir : Option String := none
  exportsDir : Option String := none
  settingsPath : Option String := none
  stopOnError : Bool := false
  maxRpm : Nat := 15
  showHelp : Bool := false
  deriving Repr, Inhabited

/-- Effective, resolved server configuration. -/
structure ServerConfig where
  host : String
  port : Nat
  stateDir : String
  workspaceRoot : String
  staticDir : String
  exportsDir : String
  settingsPath : Option String := none
  stopOnError : Bool := false
  maxRpm : Nat := 15
  deriving Repr, Inhabited

private def stripPrefixVal (arg prefixStr : String) : String :=
  (arg.drop prefixStr.length).toString

def parseCli (args : List String) : Except String CliArgs :=
  let rec go (rest : List String) (acc : CliArgs) : Except String CliArgs :=
    match rest with
    | [] => .ok acc
    | "-h" :: _ | "--help" :: _ => .ok { acc with showHelp := true }
    | "--host" :: v :: xs => go xs { acc with host := v }
    | "--port" :: v :: xs =>
      match v.toNat? with
      | some n => go xs { acc with port := n }
      | none => .error s!"Invalid --port: {v}"
    | "--state-dir" :: v :: xs => go xs { acc with stateDir := some v }
    | "--workspace" :: v :: xs => go xs { acc with workspaceRoot := some v }
    | "--static-dir" :: v :: xs => go xs { acc with staticDir := some v }
    | "--exports-dir" :: v :: xs => go xs { acc with exportsDir := some v }
    | "--settings-path" :: v :: xs => go xs { acc with settingsPath := some v }
    | "--stop-on-error" :: xs => go xs { acc with stopOnError := true }
    | "--max-rpm" :: v :: xs =>
      match v.toNat? with
      | some n => go xs { acc with maxRpm := n }
      | none => .error s!"Invalid --max-rpm: {v}"
    | arg :: xs =>
      if arg.startsWith "--host=" then
        go xs { acc with host := stripPrefixVal arg "--host=" }
      else if arg.startsWith "--port=" then
        let v := stripPrefixVal arg "--port="
        match v.toNat? with
        | some n => go xs { acc with port := n }
        | none => .error s!"Invalid --port: {v}"
      else if arg.startsWith "--state-dir=" then
        go xs { acc with stateDir := some (stripPrefixVal arg "--state-dir=") }
      else if arg.startsWith "--workspace=" then
        go xs { acc with workspaceRoot := some (stripPrefixVal arg "--workspace=") }
      else if arg.startsWith "--static-dir=" then
        go xs { acc with staticDir := some (stripPrefixVal arg "--static-dir=") }
      else if arg.startsWith "--exports-dir=" then
        go xs { acc with exportsDir := some (stripPrefixVal arg "--exports-dir=") }
      else if arg.startsWith "--settings-path=" then
        go xs { acc with settingsPath := some (stripPrefixVal arg "--settings-path=") }
      else if arg.startsWith "--max-rpm=" then
        let v := stripPrefixVal arg "--max-rpm="
        match v.toNat? with
        | some n => go xs { acc with maxRpm := n }
        | none => .error s!"Invalid --max-rpm: {v}"
      else if arg.startsWith "-" then
        .error s!"Unknown option: {arg}"
      else
        .error s!"Unexpected positional argument: {arg}"
  go args {}

def printUsage : IO Unit := do
  IO.println "Usage: server [options]"
  IO.println "Options:"
  IO.println "  --host <addr>           Bind address (default: 127.0.0.1)"
  IO.println "  --port <n>              Bind port (default: 5173)"
  IO.println "  --state-dir <path>      Directory for pid lock, logs, state (default: ~/.local/state/gemini-bridge)"
  IO.println "  --workspace <path>      Default workspace root (default: current dir)"
  IO.println "  --static-dir <path>     Static SPA directory (default: ../frontend/build)"
  IO.println "  --exports-dir <path>    Directory for chat JSON exports (default: ../exports)"
  IO.println "  --settings-path <path>  Override settings JSON path"
  IO.println "  --stop-on-error         Stop a batch on first failed command"
  IO.println "  --max-rpm <n>           Per-tab max AI requests per minute (default: 15, 0 = unlimited)"
  IO.println "  -h, --help              Show this help"

private def resolveAbsStr (cwd : System.FilePath) (raw : String) : IO String := do
  let fp ← Common.resolvePath cwd raw
  return LeanTea.Net.SafePath.normalise fp.toString

/-- Resolve CliArgs to a concrete ServerConfig with absolute normalized paths. -/
def resolveConfig (args : CliArgs) : IO ServerConfig := do
  let home := (← IO.getEnv "HOME").getD "/tmp"
  let cwd ← IO.currentDir
  let stateDir ← match args.stateDir with
    | some d => resolveAbsStr cwd d
    | none => resolveAbsStr cwd s!"{home}/.local/state/gemini-bridge"
  let workspaceRoot ← match args.workspaceRoot with
    | some w => resolveAbsStr cwd w
    | none => pure (LeanTea.Net.SafePath.normalise cwd.toString)
  let staticDir ← match args.staticDir with
    | some s => resolveAbsStr cwd s
    | none => resolveAbsStr cwd "../frontend/build"
  let exportsDir ← match args.exportsDir with
    | some e => resolveAbsStr cwd e
    | none => resolveAbsStr cwd "../exports"
  let settingsPath ← match args.settingsPath with
    | some p => some <$> resolveAbsStr cwd p
    | none => pure none
  return {
    host := args.host
    port := args.port
    stateDir := stateDir
    workspaceRoot := workspaceRoot
    staticDir := staticDir
    exportsDir := exportsDir
    settingsPath := settingsPath
    stopOnError := args.stopOnError
    maxRpm := args.maxRpm
  }

end Server
