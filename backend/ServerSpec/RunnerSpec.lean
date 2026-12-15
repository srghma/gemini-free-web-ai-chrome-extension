import Spec
import Server.Runner
import Server.Task

open Spec
open Server

namespace ServerSpec

private def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

/-- Flip `r` to `true` after `ms` milliseconds, on a background task. -/
private def flipAfter (ms : Nat) (r : IO.Ref Bool) : IO Unit := do
  let _ ← IO.asTask (show IO Unit from do
    IO.sleep (UInt32.ofNat ms)
    r.set true)
  pure ()

private def mkExec (id : Nat) (code : String) (timeoutSec : Nat) : Task :=
  { id := id, tabId := "t", kind := .execute "bash" code timeoutSec,
    mutability := .unknownOrKnownMutating, batchId := 1 }

private def newCancel : IO (IO.Ref Bool) := do
  let r : IO.Ref Bool ← IO.mkRef false
  pure r

def runnerSpec : Spec :=
  describe "server-runner" do
    it "runs echo and captures stdout" do
      let cancel ← newCancel
      let cwd ← IO.Process.getCurrentDir
      let r ← runTask (mkExec 1 "echo hello-runner" 5) cwd.toString cancel
      check "exit 0" (r.exitCode == 0)
      check "stdout contains" (r.stdout.contains "hello-runner")
      check "not cancelled" (!r.cancelled)

    it "times out a sleeping process" do
      let cancel ← newCancel
      let cwd ← IO.Process.getCurrentDir
      let r ← runTask (mkExec 2 "sleep 10" 1) cwd.toString cancel
      check "timedOut" r.timedOut
      check "not cancelled" (!r.cancelled)

    it "cancels a running process" do
      let cancel ← newCancel
      let cwd ← IO.Process.getCurrentDir
      flipAfter 300 cancel
      let r ← runTask (mkExec 3 "sleep 10" 60) cwd.toString cancel
      check "cancelled" r.cancelled
      check "not timedOut" (!r.timedOut)

    it "writes a file" do
      let dir : System.FilePath := "/tmp/runner-write-test"
      IO.FS.createDirAll dir
      let cancel ← newCancel
      let task : Task := { id := 4, tabId := "t",
                           kind := .writeFile "runner-write-test/x.txt" "hi",
                           mutability := .unknownOrKnownMutating, batchId := 1 }
      let r ← runTask task "/tmp" cancel
      check "exit 0" (r.exitCode == 0)
      check "file exists" (← (dir / "x.txt").pathExists)

end ServerSpec
