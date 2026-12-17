module


public import Server.Config

@[expose] public section

namespace Server

/-- File path holding the PID of the running server. -/
def pidFile (cfg : ServerConfig) : String :=
  s!"{cfg.stateDir}/server.pid"

/-- Read the PID stored in `path`, if the file exists and parses as a Nat. -/
def readPid (path : String) : IO (Option Nat) := do
  if !(← (path : System.FilePath).pathExists) then
    return none
  try
    let text ← IO.FS.readFile path
    return text.trimAscii.toString.toNat?
  catch e =>
    IO.eprintln s!"[PidLock] Failed to read PID file {path}: {e}"
    return none

/-- Check whether `pid` is a live process (kill -0 equivalent). -/
def processAlive (pid : Nat) : IO Bool := do
  -- Lean doesn't expose kill(2) directly; use /proc on Linux.
  if System.Platform.isWindows then
    return true  -- Can't cheaply check; treat as alive
  else
    let procDir : System.FilePath := s!"/proc/{pid}"
    procDir.pathExists

/-- Try to acquire the single-instance lock. Returns `none` on success (lock held),
`some existingPid` if another server is already running. -/
def acquirePidLock (cfg : ServerConfig) : IO (Option Nat) := do
  IO.FS.createDirAll cfg.stateDir
  let path := pidFile cfg
  match ← readPid path with
  | some existing =>
    if ← processAlive existing then
      return some existing
    else
      -- Stale lock: overwrite
      pure ()
  | none => pure ()
  let myPid ← IO.Process.getPID
  IO.FS.writeFile path (toString myPid)
  return none

/-- Release the PID lock (best-effort; called on shutdown). -/
def releasePidLock (cfg : ServerConfig) : IO Unit := do
  let path := pidFile cfg
  match ← readPid path with
  | some pid =>
    let myPid ← IO.Process.getPID
    if pid == myPid.toNat then
      try
        IO.FS.removeFile path
      catch e =>
        IO.eprintln s!"[PidLock] Failed to remove stale PID file {path}: {e}"
  | none => pure ()

end Server
