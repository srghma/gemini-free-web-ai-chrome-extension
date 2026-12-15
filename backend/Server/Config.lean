
import Std.Data.HashMap

namespace Server

/-- CLI options accepted by the `server` executable. -/
structure CliArgs where
  host : String := "127.0.0.1"
  port : Nat := 5173
  stateDir : Option String := none
  workspaceRoot : Option String := none
  stopOnError : Bool := false
  maxRpm : Nat := 20
  showHelp : Bool := false
  deriving Repr, Inhabited

/-- Effective, resolved server configuration. -/
structure ServerConfig where
  host : String
  port : Nat
  stateDir : String
  workspaceRoot : String
  stopOnError : Bool
  maxRpm : Nat
  deriving Repr, Inhabited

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
    | "--stop-on-error" :: xs => go xs { acc with stopOnError := true }
    | "--max-rpm" :: v :: xs =>
      match v.toNat? with
      | some n => go xs { acc with maxRpm := n }
      | none => .error s!"Invalid --max-rpm: {v}"
    | arg :: xs =>
      if arg.startsWith "--host=" then
        go xs { acc with host := (arg.drop 7).toString }
      else if arg.startsWith "--port=" then
        let v := (arg.drop 7).toString
        match v.toNat? with
        | some n => go xs { acc with port := n }
        | none => .error s!"Invalid --port: {v}"
      else if arg.startsWith "--state-dir=" then
        go xs { acc with stateDir := some (arg.drop 12).toString }
      else if arg.startsWith "--workspace=" then
        go xs { acc with workspaceRoot := some (arg.drop 12).toString }
      else if arg.startsWith "--max-rpm=" then
        let v := (arg.drop 10).toString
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
  IO.println "  --host <addr>          Bind address (default: 127.0.0.1)"
  IO.println "  --port <n>             Bind port (default: 5173)"
  IO.println "  --state-dir <path>     Directory for pid lock, state (default: ~/.local/state/gemini-bridge)"
  IO.println "  --workspace <path>     Default workspace root (default: current dir)"
  IO.println "  --stop-on-error        Stop a mutating batch on first failed command"
  IO.println "  --max-rpm <n>          Global throttling: max AI requests per minute (default: 20)"
  IO.println "  -h, --help             Show this help"

/-- Resolve CliArgs to a concrete ServerConfig, filling in defaults. -/
def resolveConfig (args : CliArgs) : IO ServerConfig := do
  let home ← IO.getEnv "HOME" |>.map (fun v => v.getD "/tmp")
  let stateDir ← match args.stateDir with
    | some d => pure d
    | none => pure s!"{home}/.local/state/gemini-bridge"
  let workspaceRoot ← match args.workspaceRoot with
    | some w => pure w
    | none => (IO.currentDir).map (·.toString)
  return {
    host := args.host
    port := args.port
    stateDir := stateDir
    workspaceRoot := workspaceRoot
    stopOnError := args.stopOnError
    maxRpm := args.maxRpm
  }

end Server
