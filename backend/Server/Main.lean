module

public import LeanTea.Net.Server
public import Server.Config
public import Server.PidLock
public import Server.State
public import Server.Worker
public import Server.WsRouter
public import Server.Http

@[expose] public section

open Server

def main (args : List String) : IO UInt32 := do
  let cli ← match parseCli args with
    | .ok c => pure c
    | .error err =>
      IO.eprintln err
      return 2
  if cli.showHelp then
    printUsage
    return 0
  let cfg ← resolveConfig cli
  match ← acquirePidLock cfg with
  | some existingPid =>
    IO.eprintln s!"Server already running (pid {existingPid}). Lock: {pidFile cfg}"
    return 1
  | none =>
    let rt ← RuntimeState.new cfg
    try
      IO.println s!"[server] starting on http://{cfg.host}:{cfg.port} (static={cfg.staticDir}, state={cfg.stateDir})"
      let _ ← IO.asTask (prio := .dedicated) (workerLoop rt)
      LeanTea.Net.Server.serveConcurrent
        (port := UInt16.ofNat cfg.port)
        (host := cfg.host)
        (handler := Server.httpHandler rt)
        (ws := Server.wsRouter rt)
    finally
      rt.shutdown.set true
      rt.notifyWorker
      releasePidLock cfg
    return 0
