import Server.Task
import Server.Queue
import Server.Runner
import Std.Sync.Mutex
import Std.Sync.Notify
import Server.Config

namespace Server

/-- Runtime state shared across HTTP handlers and the queue worker. -/
structure RuntimeState where
  /-- Scheduler state, guarded by a mutex. -/
  queue : Std.Mutex QueueState
  /-- Cancellation refs keyed by task id, for in-flight tasks. -/
  cancels : Std.Mutex (List (Nat × CancelRef))
  /-- Readable status for each task id. -/
  results : Std.Mutex (List (Nat × TaskResult))
  /-- Registered tab sessions (tabId, cwd). -/
  tabs : Std.Mutex (List (String × String))
  /-- Current working directory per tab. -/
  cwd : Std.Mutex String
  /-- Monotonic batch counter. -/
  nextBatch : Std.Mutex Nat
  /-- Server config flags. -/
  stopOnError : Bool
  /-- RPM limit (informational for now). -/
  maxRpm : Nat
  /-- Notify to wake the worker when tasks are enqueued. -/
  wake : Std.Notify
  /-- Set when the server begins shutting down. -/
  shutdown : IO.Ref Bool

/-- Create a fresh runtime state. -/
def RuntimeState.new (cfg : ServerConfig) : IO RuntimeState := do
  let queue ← Std.Mutex.new ({} : QueueState)
  let cancels ← Std.Mutex.new []
  let results ← Std.Mutex.new []
  let tabs ← Std.Mutex.new []
  let cwd ← Std.Mutex.new cfg.workspaceRoot
  let nextBatch ← Std.Mutex.new 1
  let wake ← Std.Notify.new
  let shutdown ← IO.mkRef false
  return {
    queue := queue
    cancels := cancels
    results := results
    tabs := tabs
    cwd := cwd
    nextBatch := nextBatch
    stopOnError := cfg.stopOnError
    maxRpm := cfg.maxRpm
    wake := wake
    shutdown := shutdown
  }

/-- Allocate a fresh batch id. -/
def allocBatch (rt : RuntimeState) : IO Nat := do
  rt.nextBatch.atomically do
    let n ← get
    set (n + 1)
    return n

end Server
