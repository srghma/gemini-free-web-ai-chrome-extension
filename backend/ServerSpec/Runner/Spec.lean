import Spec
import Server.Runner
import Server.Task
import Server.Config
import Server.PidLock
import Server.State
import Server.Worker
import Server.Http
import Lean.Data.Json
import Std.Async
import Std.Http

open Spec
open Server
open Std Async Http
open Std.Http.Server

namespace ServerSpec

private def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

private def mkTmpDir (tag : String) : IO System.FilePath := do
  let pid ← IO.Process.getPID
  let ns ← IO.monoNanosNow
  let dir : System.FilePath := s!"/tmp/gb_spec_{tag}_{pid}_{ns}"
  IO.FS.createDirAll dir
  return dir

private def rmDirRec (dir : System.FilePath) : IO Unit := do
  try
    IO.FS.removeDirAll dir
  catch _ => pure ()

/-- Cancel `tok` after `ms` milliseconds using `Async.sleep` (no polling). -/
private def cancelAfter (ms : Nat) (tok : CancelToken) : IO Unit := do
  let _ ← (show Async Unit from do
    Async.sleep (.ofNat ms)
    tok.cancel).toIO
  pure ()

private def mkExec (id : Nat) (code : String) (timeoutSec : Nat) : Task :=
  { id := id, tabId := "t", kind := .execute "bash" code timeoutSec,
    mutability := .unknownOrKnownMutating, batchId := 1 }

private def httpCall (port : UInt16) (method path : String) (body : Option String := none) :
    IO (UInt32 × String) := do
  let url := s!"http://127.0.0.1:{port.toNat}{path}"
  let mut args := #["-sS", "-m", "3", "-w", "\n%{http_code}", "-X", method, url]
  if let some b := body then
    args := args ++ #["-H", "Content-Type: application/json", "-d", b]
  let out ← IO.Process.output { cmd := "curl", args := args }
  if out.exitCode != 0 then
    throw <| IO.userError s!"curl {method} {url} failed ({out.exitCode}): {out.stderr}"
  let lines := out.stdout.trimAsciiEnd.toString.splitOn "\n"
  match lines.reverse with
  | codeStr :: revBody =>
    let code := codeStr.toNat?.getD 0
    return (UInt32.ofNat code, String.intercalate "\n" revBody.reverse)
  | [] => return (0, "")

private structure TestServer where
  rt : RuntimeState
  http : Std.Http.Server
  port : UInt16

private def withTestServer (workspace : String) (stopOnError : Bool := false)
    (body : TestServer → IO Unit) : IO Unit := do
  let cfg : ServerConfig := {
    host := "127.0.0.1"
    port := 0
    stateDir := workspace
    workspaceRoot := workspace
    stopOnError := stopOnError
    maxRpm := 20
  }
  let rt ← RuntimeState.new cfg
  let _ ← IO.asTask (prio := .dedicated) (workerLoop rt)
  let http ← Async.block do
    let addr : Net.SocketAddress := .v4 (.mk (.ofParts 127 0 0 1) 0)
    Server.serve addr ({ rt := rt } : Runtime)
  let port : UInt16 := match http.localAddr with
    | some (.v4 a) => a.port
    | _ => 0
  if port == 0 then
    throw <| IO.userError "Server did not bind an ephemeral port"
  try
    body { rt, http, port }
  finally
    rt.shutdown.set true
    rt.notifyWorker
    Async.block http.shutdownAndWait

private def waitUntilIdle (port : UInt16) (minResults : Nat) (timeoutMs : Nat := 10000) :
    IO Lean.Json := do
  let startMs ← IO.monoMsNow
  while true do
    let (code, txt) ← httpCall port "GET" "/api/state"
    check "GET /api/state 200" (code == 200)
    let j ← IO.ofExcept (Lean.Json.parse txt)
    let idle := (j.getObjValAs? Bool "isIdle").toOption.getD false
    let resArr := (j.getObjValAs? (Array Lean.Json) "results").toOption.getD #[]
    if idle && resArr.size >= minResults then
      return j
    let now ← IO.monoMsNow
    if now - startMs >= timeoutMs then
      throw <| IO.userError s!"Timed out waiting for server idle (minResults={minResults}); state={txt}"
    Async.block (Async.sleep (.ofNat 30))
  return Lean.Json.null

private def findResult (stateJson : Lean.Json) (taskId : Nat) : IO Lean.Json := do
  let arr := (stateJson.getObjValAs? (Array Lean.Json) "results").toOption.getD #[]
  for item in arr do
    if (item.getObjValAs? Nat "taskId").toOption == some taskId then
      return item
  throw <| IO.userError s!"Missing taskId {taskId} in results"

private def hasResult (stateJson : Lean.Json) (taskId : Nat) : Bool :=
  let arr := (stateJson.getObjValAs? (Array Lean.Json) "results").toOption.getD #[]
  arr.any (fun item => (item.getObjValAs? Nat "taskId").toOption == some taskId)

def runnerSpec : Spec :=
  describe "server-runner" do
    it "runs echo and captures stdout" (show IO Unit from do
      let cancel ← Std.CancellationToken.new
      let cwd ← IO.Process.getCurrentDir
      let r ← runTask (mkExec 1 "echo hello-runner" 5) cwd.toString cancel
      check "exit 0" (r.exitCode == 0)
      check "stdout contains" (r.stdout.contains "hello-runner")
      check "not cancelled" (!r.cancelled))

    it "times out a sleeping process" (show IO Unit from do
      let cancel ← Std.CancellationToken.new
      let cwd ← IO.Process.getCurrentDir
      let r ← runTask (mkExec 2 "sleep 10" 1) cwd.toString cancel
      check "timedOut" r.timedOut
      check "exitCode 124" (r.exitCode == 124)
      check "not cancelled" (!r.cancelled))

    it "cancels a running process and its child process group" (show IO Unit from do
      let cancel ← Std.CancellationToken.new
      let cwd ← IO.Process.getCurrentDir
      cancelAfter 300 cancel
      let r ← runTask (mkExec 3 "echo start; sleep 30; echo after" 60) cwd.toString cancel
      check "cancelled" r.cancelled
      check "not timedOut" (!r.timedOut)
      check "captured partial stdout" (r.stdout.contains "start")
      check "did not reach after" (!r.stdout.contains "after"))

    it "writes, detects unchanged/update, and deletes files with normalized newlines" (show IO Unit from do
      let dir ← mkTmpDir "fs"
      try
        let cancel ← Std.CancellationToken.new
        let t1 : Task := { id := 4, tabId := "t",
                           kind := .writeFile "sub/x.txt" "hi  \r\n\n",
                           mutability := .unknownOrKnownMutating, batchId := 1 }
        let r1 ← runTask t1 dir.toString cancel
        check "exit 0" (r1.exitCode == 0)
        check "CREATE output" (r1.stdout.startsWith "CREATE:")
        let content ← IO.FS.readFile (dir / "sub" / "x.txt")
        check "normalized content" (content == "hi\n")

        let r2 ← runTask t1 dir.toString cancel
        check "UNCHANGED output" (r2.stdout.startsWith "UNCHANGED:")

        let t3 := { t1 with kind := .writeFile "sub/x.txt" "bye" }
        let r3 ← runTask t3 dir.toString cancel
        check "UPDATE output" (r3.stdout.startsWith "UPDATE:")

        let t4 := { t1 with kind := .deleteFile "sub/x.txt" }
        let r4 ← runTask t4 dir.toString cancel
        check "DELETED output" (r4.stdout.startsWith "DELETED:")
        check "file removed" (!(← (dir / "sub" / "x.txt").pathExists))

        let r5 ← runTask t4 dir.toString cancel
        check "MISSING output" (r5.stdout.startsWith "MISSING:")
      finally
        rmDirRec dir)

    it "pid lock enforces single instance and recovers from stale lock" (show IO Unit from do
      let dir ← mkTmpDir "pid"
      try
        let cfg : ServerConfig := {
          host := "127.0.0.1", port := 0, stateDir := dir.toString,
          workspaceRoot := dir.toString, stopOnError := false, maxRpm := 20
        }
        let first ← acquirePidLock cfg
        check "acquired" first.isNone
        let second ← acquirePidLock cfg
        let myPid ← IO.Process.getPID
        check "blocked by live pid" (second == some myPid.toNat)
        releasePidLock cfg
        check "lock removed" (!(← (pidFile cfg : System.FilePath).pathExists))
        -- Write a stale PID and verify acquirePidLock overwrites it
        IO.FS.writeFile (pidFile cfg) "99999999"
        let third ← acquirePidLock cfg
        check "stale lock overwritten" third.isNone
        releasePidLock cfg
      finally
        rmDirRec dir)

    it "e2e HTTP: parallel readonly and serial mutating scheduling" (show IO Unit from do
      let dir ← mkTmpDir "e2e_sched"
      try
        withTestServer dir.toString false fun srv => do
          let (hc, hbody) ← httpCall srv.port "GET" "/health"
          check "health 200" (hc == 200 && hbody.contains "true")

          -- 2 readonly tasks sleeping 0.5s should run in parallel (< 0.95s)
          let t0 ← IO.monoMsNow
          let (ec1, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"readonly\",\"lang\":\"bash\",\"code\":\"sleep 0.5; echo r1\",\"timeoutSec\":10},{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"readonly\",\"lang\":\"bash\",\"code\":\"sleep 0.5; echo r2\",\"timeoutSec\":10}]")
          check "enqueue readonly 200" (ec1 == 200)
          let st1 ← waitUntilIdle srv.port 2
          let dtRo := (← IO.monoMsNow) - t0
          check s!"readonly parallel ({dtRo}ms < 950ms)" (dtRo < 950)
          let r1 ← findResult st1 1
          let r2 ← findResult st1 2
          check "r1 stdout" ((r1.getObjValAs? String "stdout").toOption == some "r1\n")
          check "r2 stdout" ((r2.getObjValAs? String "stdout").toOption == some "r2\n")

          -- 2 mutating tasks sleeping 0.35s must run sequentially (>= 650ms)
          let t1 ← IO.monoMsNow
          let (ec2, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"sleep 0.35; echo m1\",\"timeoutSec\":10},{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"sleep 0.35; echo m2\",\"timeoutSec\":10}]")
          check "enqueue mutating 200" (ec2 == 200)
          let st2 ← waitUntilIdle srv.port 4
          let dtMut := (← IO.monoMsNow) - t1
          check s!"mutating serial ({dtMut}ms >= 650ms)" (dtMut >= 650)
          let r3 ← findResult st2 3
          let r4 ← findResult st2 4
          check "m1 stdout" ((r3.getObjValAs? String "stdout").toOption == some "m1\n")
          check "m2 stdout" ((r4.getObjValAs? String "stdout").toOption == some "m2\n")
      finally
        rmDirRec dir)

    it "e2e HTTP: cancels running process group and pending task" (show IO Unit from do
      let dir ← mkTmpDir "e2e_cancel"
      try
        withTestServer dir.toString false fun srv => do
          let (ec, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"echo start; sleep 30; echo after\",\"timeoutSec\":60},{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"echo should_not_run\",\"timeoutSec\":60}]")
          check "enqueue 200" (ec == 200)
          Async.block (Async.sleep (.ofNat 250))

          let (c2, _) ← httpCall srv.port "POST" "/api/cancel/2"
          check "cancel pending 200" (c2 == 200)
          let t0 ← IO.monoMsNow
          let (c1, _) ← httpCall srv.port "POST" "/api/cancel/1"
          check "cancel running 200" (c1 == 200)

          let st ← waitUntilIdle srv.port 2 3000
          let dt := (← IO.monoMsNow) - t0
          check s!"cancel responsive ({dt}ms < 1500ms)" (dt < 1500)

          let r1 ← findResult st 1
          check "task 1 cancelled" ((r1.getObjValAs? Bool "cancelled").toOption == some true)
          let out1 := (r1.getObjValAs? String "stdout").toOption.getD ""
          check "task 1 captured start" (out1.contains "start")
          check "task 1 skipped after" (!out1.contains "after")

          let r2 ← findResult st 2
          check "task 2 cancelled" ((r2.getObjValAs? Bool "cancelled").toOption == some true)
          check "task 2 empty stdout" ((r2.getObjValAs? String "stdout").toOption == some "")
      finally
        rmDirRec dir)

    it "e2e HTTP: fs ops, --stop-on-error, and timeout" (show IO Unit from do
      let dir ← mkTmpDir "e2e_fs_stop"
      try
        IO.FS.createDirAll (dir / "sub")
        withTestServer dir.toString true fun srv => do
          let (ec1, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"cd\",\"mutability\":\"unknownOrKnownMutating\",\"path\":\"sub\"},{\"tabId\":\"t1\",\"kind\":\"writeFile\",\"mutability\":\"unknownOrKnownMutating\",\"path\":\"a.txt\",\"content\":\"hello  \\r\\n\\n\"},{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"readonly\",\"lang\":\"bash\",\"code\":\"cat a.txt\",\"timeoutSec\":5},{\"tabId\":\"t1\",\"kind\":\"deleteFile\",\"mutability\":\"unknownOrKnownMutating\",\"path\":\"a.txt\"}]")
          check "enqueue fs 200" (ec1 == 200)
          let st1 ← waitUntilIdle srv.port 4
          let r1 ← findResult st1 1
          let r2 ← findResult st1 2
          let r3 ← findResult st1 3
          let r4 ← findResult st1 4
          check "cd ok" ((r1.getObjValAs? Nat "exitCode").toOption == some 0)
          check "write CREATE" (((r2.getObjValAs? String "stdout").toOption.getD "").startsWith "CREATE:")
          check "cat in new cwd" ((r3.getObjValAs? String "stdout").toOption == some "hello\n")
          check "delete DELETED" (((r4.getObjValAs? String "stdout").toOption.getD "").startsWith "DELETED:")

          -- --stop-on-error cancels task 6 in same batch when task 5 fails
          let (ec2, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"exit 7\",\"timeoutSec\":5},{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"unknownOrKnownMutating\",\"lang\":\"bash\",\"code\":\"echo never\",\"timeoutSec\":5}]")
          check "enqueue fail batch 200" (ec2 == 200)
          let st2 ← waitUntilIdle srv.port 5
          let r5 ← findResult st2 5
          check "task 5 exit 7" ((r5.getObjValAs? Nat "exitCode").toOption == some 7)
          check "task 6 cancelled by stop-on-error" (!hasResult st2 6)

          -- timeout
          let (ec3, _) ← httpCall srv.port "POST" "/api/enqueue" (some
            "[{\"tabId\":\"t1\",\"kind\":\"execute\",\"mutability\":\"readonly\",\"lang\":\"bash\",\"code\":\"sleep 10\",\"timeoutSec\":1}]")
          check "enqueue timeout 200" (ec3 == 200)
          let st3 ← waitUntilIdle srv.port 6
          let r7 ← findResult st3 7
          check "task 7 timedOut" ((r7.getObjValAs? Bool "timedOut").toOption == some true)
          check "task 7 exit 124" ((r7.getObjValAs? Nat "exitCode").toOption == some 124)
      finally
        rmDirRec dir)

end ServerSpec
