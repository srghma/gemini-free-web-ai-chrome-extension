module

public import Server.Task

@[expose] public section

namespace Server

/-- Single global sequential FIFO queue state. -/
structure QueueState where
  pending : Array Task := #[]
  running : Option Nat := none
  completed : Array TaskResult := #[]
  nextId : Nat := 1
  deriving Inhabited

def enqueue (q : QueueState) (tabId : String) (cmd : AiResponseParser.ToolCommand)
    (batchId : Nat) (blockId? : Option String := none)
    (action : ApiTypes.Frontend.GetState.CodeBlockAction := .execute)
    (autoSubmit : Bool := true) : QueueState × Task :=
  let task := Task.ofToolCommand q.nextId tabId cmd batchId blockId? action autoSubmit
  ({ q with pending := q.pending.push task, nextId := q.nextId + 1 }, task)

/-- Schedule at most one pending task when nothing is currently running. -/
def schedule (q : QueueState) : QueueState × Option Task :=
  match q.running with
  | some _ => (q, none)
  | none =>
    match q.pending[0]? with
    | none => (q, none)
    | some head =>
      let q' := { q with
        pending := q.pending.extract 1 q.pending.size
        running := some head.id }
      (q', some head)

def complete (q : QueueState) (r : TaskResult) : QueueState :=
  { q with
    running := match q.running with
      | some id => if id == r.taskId then none else some id
      | none => none
    completed := q.completed.push r }

/-- Remove all pending tasks belonging to `batchId`, returning the removed tasks. -/
def cancelBatchPendingWithTasks (q : QueueState) (batchId : Nat) : QueueState × Array Task :=
  let (dropped, kept) := q.pending.partition (fun t => t.batchId == batchId)
  ({ q with pending := kept }, dropped)

def cancelBatchPending (q : QueueState) (batchId : Nat) : QueueState :=
  (cancelBatchPendingWithTasks q batchId).1

def cancelBatchScriptsWithTasks (q : QueueState) (batchId : Nat) : QueueState × Array Task :=
  let isScript : Task → Bool
    | { cmd := .core (.execute ..), .. } => true
    | { cmd := .ailib (.run ..), .. } => true
    | _ => false
  let (dropped, kept) := q.pending.partition (fun t => t.batchId == batchId && isScript t)
  ({ q with pending := kept }, dropped)

/-- Remove pending tasks matching `taskId?` or `blockId?`, returning the removed tasks. -/
def cancelPendingMatching (q : QueueState) (taskId? : Option Nat) (blockId? : Option String) :
    QueueState × Array Task :=
  let matchesTask (t : Task) : Bool :=
    (match taskId? with | some tid => t.id == tid | none => false) ||
    (match blockId? with | some bid => t.blockId? == some bid | none => false)
  let (dropped, kept) := q.pending.partition matchesTask
  ({ q with pending := kept }, dropped)

def isIdle (q : QueueState) : Bool :=
  q.pending.isEmpty && q.running.isNone

def orderedResults (q : QueueState) : Array TaskResult :=
  q.completed.qsort (fun a b => a.taskId < b.taskId)

end Server
