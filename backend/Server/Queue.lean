import Server.Task

namespace Server

structure QueueState where
  pending : Array Task := #[]
  runningReadonly : Array Nat := #[]
  runningMutating : Option Nat := none
  completed : Array TaskResult := #[]
  nextId : Nat := 1
  stopOnError : Bool := false
  deriving Repr, Inhabited

def enqueue (q : QueueState) (tabId : String) (kind : TaskKind) (mutability : Mutability)
    (batchId : Nat) : QueueState × Task :=
  let task : Task := { id := q.nextId, tabId, kind, mutability, batchId }
  ({ q with pending := q.pending.push task, nextId := q.nextId + 1 }, task)

private def takeReadonly (rest : Array Task) : Array Task × Array Task :=
  let rec go (fuel idx : Nat) (acc : Array Task) : Array Task × Array Task :=
    match fuel with
    | 0 => (acc, rest.extract idx rest.size)
    | fuel + 1 =>
      match rest[idx]? with
      | none => (acc, rest.extract idx rest.size)
      | some t =>
        match t.mutability with
        | .readonly => go fuel (idx + 1) (acc.push t)
        | .unknownOrKnownMutating => (acc, rest.extract idx rest.size)
  go rest.size 0 #[]

def schedule (q : QueueState) : QueueState × Array Task :=
  match q.pending[0]? with
  | none => (q, #[])
  | some head =>
    match head.mutability with
    | .unknownOrKnownMutating =>
      match q.runningMutating with
      | some _ => (q, #[])
      | none =>
        let q := { q with
          pending := q.pending.extract 1 q.pending.size
          runningMutating := some head.id }
        (q, #[head])
    | .readonly =>
      let (launch, remaining) := takeReadonly q.pending
      let ids := launch.map (·.id)
      let q := { q with
        pending := remaining
        runningReadonly := q.runningReadonly ++ ids }
      (q, launch)

def complete (q : QueueState) (r : TaskResult) : QueueState :=
  { q with
    runningReadonly := q.runningReadonly.filter (· != r.taskId)
    runningMutating := match q.runningMutating with
      | some id => if id == r.taskId then none else some id
      | none => none
    completed := q.completed.push r }

def cancelBatchPending (q : QueueState) (batchId : Nat) : QueueState :=
  { q with pending := q.pending.filter (fun t => t.batchId != batchId) }

def isIdle (q : QueueState) : Bool :=
  q.pending.isEmpty && q.runningReadonly.isEmpty && q.runningMutating.isNone

def orderedResults (q : QueueState) : Array TaskResult :=
  q.completed.qsort (fun a b => a.taskId < b.taskId)

end Server
