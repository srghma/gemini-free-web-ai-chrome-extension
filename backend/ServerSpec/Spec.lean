module

public import Spec
public import Server.Queue
public import Server.Task
public import ServerSpec.Runner.Spec

@[expose] public section

open Spec
open Server
open AiResponseParser
open AiResponseParser.KnownCodeLanguages

namespace ServerSpec

private def nes (s : String) (h : s.toSlice.isEmpty = false := by decide) :
    NonEmpty.StringSlice.NonEmptyStringSlice :=
  ⟨s.toSlice, h⟩

private def mkTask (q : QueueState) (batch : Nat := 1) (blockId? : Option String := none) :
    QueueState × Task :=
  let cmd : ToolCommand := .core (.execute .bash (nes "echo") ValidMinutesDuration.default1h)
  enqueue q "tab" cmd batch blockId?

private def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

def queueSpec : Spec :=
  describe "server-queue" do
    it "launches at most one task sequentially" do
      let q0 : QueueState := {}
      let (q1, t1) := mkTask q0
      let (q2, t2) := mkTask q1
      let (q3, launched1) := schedule q2
      check "first task launched" ((launched1.map (fun (t : Server.Task) => t.id)) == some t1.id)
      check "running set to t1" (q3.running == some t1.id)
      check "t2 remains pending" (q3.pending.size == 1 && (q3.pending[0]?.map (fun (t : Server.Task) => t.id)) == some t2.id)
      let (q4, launched2) := schedule q3
      check "second waits while running" (launched2.isNone)
      check "queue unchanged" (q4.pending.size == 1)

    it "complete clears running and allows next FIFO task" do
      let q0 : QueueState := {}
      let (q1, t1) := mkTask q0
      let (q2, t2) := mkTask q1
      let (q3, _) := schedule q2
      let r1 : TaskResult := {
        taskId := t1.id, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := ""
      }
      let q4 := complete q3 r1
      check "running cleared" (q4.running.isNone)
      check "result recorded" (q4.completed.size == 1)
      let (q5, launched2) := schedule q4
      check "t2 launched next" ((launched2.map (fun (t : Server.Task) => t.id)) == some t2.id)
      check "pending now empty" (q5.pending.isEmpty)

    it "cancelBatchPending cancels only target batch" do
      let q0 : QueueState := {}
      let (q1, _) := mkTask q0 7
      let (q2, _) := mkTask q1 7
      let (q3, _) := mkTask q2 8
      let q4 := cancelBatchPending q3 7
      check "batch 7 gone, batch 8 stays" (q4.pending.size == 1 && (q4.pending[0]?.map (fun (t : Server.Task) => t.batchId)) == some 8)

    it "cancelPendingMatching filters by taskId or blockId" do
      let q0 : QueueState := {}
      let (q1, t1) := mkTask q0 1 (some "b1")
      let (q2, _) := mkTask q1 1 (some "b2")
      let (q3, _) := mkTask q2 1 (some "b3")
      let (q4, d1) := cancelPendingMatching q3 (some t1.id) none
      check "dropped t1" (d1.size == 1 && (d1[0]?.map (fun (t : Server.Task) => t.id)) == some t1.id && q4.pending.size == 2)
      let (q5, d2) := cancelPendingMatching q4 none (some "b2")
      check "dropped b2" (d2.size == 1 && (d2[0]?.map (fun (t : Server.Task) => t.blockId?)) == some (some "b2") && q5.pending.size == 1)

    it "isIdle reflects both pending and running" do
      let q0 : QueueState := {}
      check "initial idle" (isIdle q0)
      let (q1, t1) := mkTask q0
      check "pending not idle" (!isIdle q1)
      let (q2, _) := schedule q1
      check "running not idle" (!isIdle q2)
      let q3 := complete q2 {
        taskId := t1.id, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := ""
      }
      check "completed idle" (isIdle q3)

    it "orderedResults sorts by task id" do
      let q0 : QueueState := { completed := #[
        { taskId := 3, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" },
        { taskId := 1, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" },
        { taskId := 2, exitCode := 0, timedOut := false, cancelled := false, stdout := "", stderr := "" }] }
      let ord := orderedResults q0
      check "sorted" (ord.size == 3 && ord[0]!.taskId == 1 && ord[2]!.taskId == 3)

end ServerSpec

def main (args : List String) : IO UInt32 :=
  Spec.runSpecAndReturnExitCode args Spec.defaultReporterBuilders do
    ServerSpec.queueSpec
    ServerSpec.codecAndApiTypesSpec
    ServerSpec.commonExecSpec
    ServerSpec.phase2ModulesSpec
    ServerSpec.runnerSpec
    ServerSpec.e2eServerSpec
