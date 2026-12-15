import Server.Config
import Server.PidLock
import Server.State
import Server.Worker
import Server.Http
import Std.Http

open Std Async Http
open Std.Http.Server

namespace Server

/-- Runtime handed to the HTTP handler. -/
structure Runtime where
  rt : RuntimeState

instance : Handler Runtime where
  onRequest self req := route self.rt req

end Server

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
    try
      IO.println s!"[server] starting on {cfg.host}:{cfg.port} (state={cfg.stateDir})"
      let rt ← RuntimeState.new cfg
      -- Start the scheduler worker in the background.
      let _ ← IO.asTask (prio := .dedicated) (workerLoop rt)
      Async.block do
        let addr : Net.SocketAddress :=
          .v4 (.mk (.ofParts 127 0 0 1) (UInt16.ofNat cfg.port))
        let server ← Server.serve addr (Runtime.mk rt)
        server.waitShutdown
    finally
      releasePidLock cfg
    return 0
