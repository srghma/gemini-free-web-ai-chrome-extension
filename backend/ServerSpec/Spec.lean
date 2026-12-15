import Spec
import Server.Queue
import Server.Task
import ServerSpec.RunnerSpec

open Spec
open Server

namespace ServerSpec

private def mkTask (q : QueueState) (muty : Mutability) (batch : Nat := 1) : QueueState × Task :=
  enqueue q "tab" (.execute "bash" "echo" 5) muty batch

private def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

def queueSpec : Spec :=
  describe "server-queue" do
    it "mutating runs exclusively" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 .unknownOrKnownMutating
      let (q2, _) := mkTask q1 .unknownOrKnownMutating
      let (q3, launch) := schedule q2
      check "one launched" (launch.size == 1)
      check "mutating slot busy" (q3.runningMutating.isSome)
      let (_q4, launch2) := schedule q3
      check "second waits" (launch2.isEmpty)

    it "readonly run in parallel" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 .readonly
      let (q2, _) := mkTask q1 .readonly
      let (q3, launch) := schedule q2
      check "both launched" (launch.size == 2)
      check "none mutating" (q3.runningMutating.isNone)
      check "two readonly running" (q3.runningReadonly.size == 2)

    it "mutating at head blocks later readonly" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 .unknownOrKnownMutating
      let (q2, _) := mkTask q1 .readonly
      let (q3, launch) := schedule q2
      check "only mutating launched" (launch.size == 1)
      check "readonly still pending" (q3.pending.size == 1)

    it "readonly prefix launches before mutating" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 .readonly
      let (q2, _) := mkTask q1 .readonly
      let (q3, _) := mkTask q2 .unknownOrKnownMutating
      let (q4, launch) := schedule q3
      check "two readonly launched" (launch.size == 2)
      check "mutating pending" (q4.pending.size == 1)

    it "complete frees mutating slot" do
      let q0 : QueueState := {}
      let (q1, t1) := mkTask q0 .unknownOrKnownMutating
      let (q2, launch) := schedule q1
      check "launched" (launch.size == 1)
      let r : TaskResult := { taskId := t1.id, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" }
      let q3 := complete q2 r
      check "slot free" (q3.runningMutating.isNone)
      check "result recorded" (q3.completed.size == 1)

    it "stop-on-error cancels pending batch" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 .unknownOrKnownMutating 7
      let (q2, _) := mkTask q1 .unknownOrKnownMutating 7
      let (q3, _) := mkTask q2 .unknownOrKnownMutating 8
      let q4 := cancelBatchPending q3 7
      check "batch 7 gone, batch 8 stays" (q4.pending.size == 1 && q4.pending[0]!.batchId == 8)

    it "orderedResults sorts by task id" do
      let q0 : QueueState := { completed := #[
        { taskId := 3, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" },
        { taskId := 1, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" },
        { taskId := 2, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" }] }
      let ord := orderedResults q0
      check "sorted" (ord.size == 3 && ord[0]!.taskId == 1 && ord[2]!.taskId == 3)

end ServerSpec

def main (args : List String) : IO UInt32 :=
  Spec.runSpecAndReturnExitCode args Spec.defaultReporterBuilders do ServerSpec.queueSpec; ServerSpec.runnerSpec
