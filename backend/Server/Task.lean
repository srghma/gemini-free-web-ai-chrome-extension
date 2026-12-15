namespace Server

/-- Mutability classification of a task; drives scheduling policy. -/
inductive Mutability where
  | readonly
  | unknownOrKnownMutating
  deriving Repr, BEq, DecidableEq, Inhabited

/-- What a task should do. -/
inductive TaskKind where
  | execute (lang : String) (code : String) (timeoutSec : Nat)
  | writeFile (path : String) (content : String)
  | deleteFile (path : String)
  | cd (path : String)
  deriving Repr, BEq, Inhabited

/-- A unit of work in the queue. -/
structure Task where
  id : Nat
  tabId : String
  kind : TaskKind
  mutability : Mutability
  batchId : Nat
  deriving Repr, Inhabited

/-- Result of running a task. -/
structure TaskResult where
  taskId : Nat
  exitCode : UInt32
  timedOut : Bool
  cancelled : Bool
  stdout : String
  stderr : String
  deriving Repr, Inhabited

end Server
