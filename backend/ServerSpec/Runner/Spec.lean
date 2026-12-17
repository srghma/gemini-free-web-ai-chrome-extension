import Spec
import Lean.Data.Json
import Std.Async
import Std.Async.TCP
import LeanTea.Net.Server
import LeanTea.Net.WebSocket
import AiResponseParser
import Common.CommandExec
import TsJsonCodecExtra
import ApiTypes.Extension.Envelope.In
import ApiTypes.Extension.TabChatUpdate.In
import ApiTypes.Extension.TabConnected.In
import ApiTypes.Frontend.GetState.Out
import ApiTypes.Frontend.SetServerConfig.In
import Server.Runner
import Server.Task
import Server.Config
import Server.PidLock
import Server.State
import Server.Worker
import Server.WsRouter
import Server.Http
import Server.Settings
import Server.RateLimiter
import Server.PromptQueue
import Server.FsOps
import Server.Logger

open Spec
open Lean
open Std.Async
open Std.Async.TCP
open AiResponseParser
open AiResponseParser.KnownCodeLanguages
open Server
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open ApiTypes.Extension.Envelope
open ApiTypes.Extension.TabConnected
open ApiTypes.Extension.TabChatUpdate
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.SetServerConfig

namespace ServerSpec

private def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

private def nes (s : String) (h : s.toSlice.isEmpty = false := by decide) :
    NonEmpty.StringSlice.NonEmptyStringSlice :=
  ⟨s.toSlice, h⟩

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

private def cancelAfter (ms : Nat) (tok : CancelToken) : IO Unit := do
  let _ ← IO.asTask (prio := .dedicated) (show IO Unit from do
    Std.Async.Async.block (Std.Async.sleep (.ofNat ms))
    tok.cancel)
  pure ()

private def mkExec (id : Nat) (code : String) (timeoutSec : Nat := 60) : Server.Task :=
  let dur := (ValidMinutesDuration.parse? s!"{timeoutSec}s").getD ValidMinutesDuration.default1h
  let codeNes := (NonEmpty.StringSlice.NonEmptyStringSlice.fromString? code).getD (nes "echo")
  let cmd : ToolCommand := .core (.execute .bash codeNes dur)
  { Task.ofToolCommand id "t" cmd 1 with timeoutSec := timeoutSec }

private def mkVp (path : String) : IO ValidFilePath :=
  match ValidFilePath.fromString? path with
  | some vp => pure vp
  | none => throw <| IO.userError s!"invalid test path: {path}"

private def mkWrite (id : Nat) (path content : String) : IO Server.Task := do
  let vp ← mkVp path
  let cmd : ToolCommand := .ailib (.writeNewFile vp content false)
  return Task.ofToolCommand id "t" cmd 1

private def mkDelete (id : Nat) (path : String) : IO Server.Task := do
  let vp ← mkVp path
  let cmd : ToolCommand := .core (.delete vp)
  return Task.ofToolCommand id "t" cmd 1

private def httpCall (port : UInt16) (method path : String) (body : Option String := none)
    (timeoutSec : Nat := 5) : IO (UInt32 × String) := do
  let url := s!"http://127.0.0.1:{port.toNat}{path}"
  let mut args := #["-sS", "--path-as-is", "-m", toString timeoutSec, "-w", "\n%{http_code}", "-X", method, url]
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
  port : UInt16

private def findServerExe : IO String := do
  for cand in ["./.lake/build/bin/server", "backend/.lake/build/bin/server"] do
    if ← (cand : System.FilePath).pathExists then
      return cand
  throw <| IO.userError "server binary not found (build it: lake build server)"

private def withTestServer (workspace : String) (staticDir : String := workspace)
    (stopOnError : Bool := false) (body : TestServer → IO Unit) : IO Unit := do
  let exe ← findServerExe
  let port : UInt16 := 18769
  let mut args := #[
    "--host", "127.0.0.1",
    "--port", toString port.toNat,
    "--state-dir", workspace,
    "--workspace", workspace,
    "--static-dir", staticDir,
    "--exports-dir", s!"{workspace}/exports",
    "--settings-path", s!"{workspace}/settings.json",
    "--max-rpm", "15"
  ]
  if stopOnError then
    args := args.push "--stop-on-error"
  let child ← IO.Process.spawn {
    cmd := exe
    args := args
    stdin := .null
    stdout := .null
    stderr := .null
  }
  try
    let mut ready := false
    for _ in [:40] do
      let ok ← try
        let (code, _) ← httpCall port "GET" "/health" none 1
        pure (code == 200)
      catch _ =>
        pure false
      if ok then
        ready := true
        break
      Std.Async.Async.block (Std.Async.sleep (.ofNat 50))
    if !ready then
      throw <| IO.userError "Test server did not become healthy in time"
    body { port }
  finally
    try child.kill (force := true) catch _ => pure ()
    try discard <| child.wait catch _ => pure ()

private def fetchState (port : UInt16) : IO GetStateOut := do
  let (code, txt) ← httpCall port "GET" "/api/state"
  check "GET /api/state 200" (code == 200)
  let j ← IO.ofExcept (Json.parse txt)
  match getStateOutNamed.codec.codec.decode j with
  | .ok st => return st
  | .error e => throw <| IO.userError s!"Failed decoding GetStateOut: {e}\n{txt}"

private def waitUntilIdle (port : UInt16) (minCompletedPlusFailed : Nat) (timeoutMs : Nat := 10000) :
    IO GetStateOut := do
  let startMs ← IO.monoMsNow
  while true do
    let st ← fetchState port
    if st.queueDepth == 0 && (st.tasksCompleted + st.tasksFailed) >= minCompletedPlusFailed then
      return st
    if (← IO.monoMsNow) - startMs >= timeoutMs then
      throw <| IO.userError s!"Timed out waiting for idle (min={minCompletedPlusFailed})"
    Std.Async.Async.block (Std.Async.sleep (.ofNat 30))
  fetchState port

def codecAndApiTypesSpec : Spec :=
  describe "api-types-codecs" do
    it "round-trips ExtensionWsIn envelope variants" do
      let sample : ExtensionWsIn := .tabConnected {
        tabId := "t1"
        provider := some "aistudio"
        title := "Test Chat"
        turns := #[{ id := "turn_1", type := .user, status := .completed, userContent := some "hi" }]
        promptText := "draft"
        buttonLabel := "Run"
        preferenceVote := none
      }
      let encoded := Codec.encodeRaw extensionWsInNamed.codec.codec sample
      match extensionWsInNamed.codec.codec.decode encoded with
      | .ok (.tabConnected p) =>
        check "tabId preserved" (p.tabId == "t1" && p.turns.size == 1 && p.title == "Test Chat")
      | _ => throw <| IO.userError "ExtensionWsIn round-trip failed"

    it "preserves tri-state preferenceVote in TabChatUpdateIn" do
      let jAbsent := Json.mkObj [("event", .str "tab_chat_update"), ("tabId", .str "t1")]
      let jNull := Json.mkObj [("event", .str "tab_chat_update"), ("tabId", .str "t1"), ("preferenceVote", .null)]
      let dAbsent ← IO.ofExcept (tabChatUpdateInNamed.codec.codec.decode jAbsent)
      let dNull ← IO.ofExcept (tabChatUpdateInNamed.codec.codec.decode jNull)
      check "absent -> none" (dAbsent.preferenceVote == none)
      check "null -> some none" (dNull.preferenceVote == some none)

    it "round-trips SetServerConfigIn partial patches" do
      let inp : SetServerConfigIn := {
        stopOnError := some true
        maxRpm := some 30
        promptQueue := some { delayMs := some 250 }
      }
      let j := Codec.encodeRaw setServerConfigInNamed.codec.codec inp
      let dec ← IO.ofExcept (setServerConfigInNamed.codec.codec.decode j)
      check "stopOnError" (dec.stopOnError == some true)
      check "maxRpm" (dec.maxRpm == some 30)
      check "promptQueue delayMs" ((dec.promptQueue.bind (·.delayMs)) == some 250)

def commonExecSpec : Spec :=
  describe "common-command-exec" do
    it "extracts executable items and runs dry-run cd/write/execute/delete" do
      let dir ← mkTmpDir "common_exec"
      try
        let md := "CD sub\nWRITE a.txt\n```txt\nhello\n```\nEXECUTE\n```bash\necho ok\n```\nDELETE a.txt"
        let items := Common.extractExecutableItems (AiResponseParser.parseResponse md)
        let cmds := items.filterMap fun | Common.ExtractedItem.command c => some c | _ => none
        check "4 commands extracted" (cmds.length == 4)
        let mut cwd : System.FilePath := dir
        let mut outs : Array String := #[]
        for c in cmds do
          let (r, nextCwd?) ← Common.runToolCommand c cwd none true
          check "dry-run exit 0" (r.exitCode == 0)
          outs := outs.push r.stdout
          if let some nc := nextCwd? then cwd := nc
        check "cd dry-run" (outs[0]!.startsWith "[DRY-RUN] CD")
        check "write dry-run" (outs[1]!.startsWith "[DRY-RUN] WRITE")
        check "execute dry-run" (outs[2]!.startsWith "[DRY-RUN] EXECUTE")
        check "delete dry-run" (outs[3]!.startsWith "[DRY-RUN] DELETE")
      finally
        rmDirRec dir

def phase2ModulesSpec : Spec :=
  describe "server-phase2-modules" do
    it "persists and patches Settings with default maxRpm = 15" do
      let dir ← mkTmpDir "settings"
      try
        let cfg : ServerConfig := {
          host := "127.0.0.1", port := 0, stateDir := dir.toString,
          workspaceRoot := dir.toString, staticDir := dir.toString,
          exportsDir := dir.toString, settingsPath := some s!"{dir}/settings.json",
          stopOnError := false, maxRpm := 15
        }
        let s0 ← loadSettings cfg
        check "default maxRpm 15" (s0.maxRpm == 15)
        check "default stopOnError false" (!s0.stopOnError)
        let s1 ← patchAndSaveSettings cfg s0 { stopOnError := some true, maxRpm := some 25 }
        check "patched" (s1.stopOnError && s1.maxRpm == 25)
        let s2 ← loadSettings cfg
        check "reloaded from disk" (s2.stopOnError && s2.maxRpm == 25)
      finally
        rmDirRec dir

    it "enforces sliding-window RateLimiter (15 RPM default, 0 unlimited)" do
      let mut rl : RateLimiterState := {}
      for i in [0:15] do
        let (ok, rl') := rl.tryConsume "tab1" 15 (1000 + i * 10)
        check s!"slot {i} allowed" ok
        rl := rl'
      let (ok16, rlBlocked) := rl.tryConsume "tab1" 15 2000
      check "16th blocked" (!ok16)
      check "waitMs > 0" (rlBlocked.waitMs "tab1" 15 2000 > 0)
      let (okAfterWindow, _) := rlBlocked.tryConsume "tab1" 15 62000
      check "allowed after 60s window" okAfterWindow
      let (okUnlimited, _) := rlBlocked.tryConsume "tab1" 0 2000
      check "maxRpm = 0 unlimited" okUnlimited

    it "evaluates PromptQueue decideQueueDrain rules" do
      let item : QueuedPromptItem := { id := "1", text := "next", createdAt := "2026-01-01 00:00:00" }
      let baseTab : TabState := { tabId := "t1", cwd := "/tmp", promptQueue := #[item] }
      let cfg : PromptQueueConfig := {}
      check "sends single when idle" (decideQueueDrain baseTab cfg false == DrainDecision.sendSingle item)
      check "skips when printing" (decideQueueDrain { baseTab with isPrinting := true } cfg false == DrainDecision.skip)
      check "skips when active batch" (decideQueueDrain baseTab cfg true == DrainDecision.skip)
      check "skips on error when pauseOnError" (decideQueueDrain { baseTab with lastCommandFailed := true } cfg false == DrainDecision.skip)
      let item2 : QueuedPromptItem := { id := "2", text := "two", createdAt := "2026-01-01 00:00:01" }
      let multiTab := { baseTab with promptQueue := #[item, item2] }
      match decideQueueDrain multiTab { cfg with combineAll := true } false with
      | .sendCombined _ txt => check "combined text" (txt == "next\n\ntwo")
      | _ => throw <| IO.userError "Expected sendCombined"

    it "lists directories, plans extract, and applies extract" do
      let dir ← mkTmpDir "fsops"
      try
        IO.FS.createDirAll (dir / "alpha")
        IO.FS.createDirAll (dir / "beta")
        IO.FS.createDirAll (dir / ".hidden")
        let dirs ← listDirectories dir.toString ""
        check "lists visible dirs only" (dirs == #["alpha/", "beta/"])
        let planned ← planWriteFiles dir.toString #[{ relativePath := "sub/f.txt", content := "hi  \r\n" }]
        check "planned CREATE" (planned.size == 1 && planned[0]!.action == ApiTypes.Frontend.PlanExtract.ExtractAction.create && planned[0]!.normalizedNewContent == "hi\n")
        let applied ← applyWriteFiles dir.toString #[{ relativePath := "sub/f.txt", content := "hi  \r\n" }]
        check "applied ok" (applied.size == 1 && applied[0]!.ok)
        let planned2 ← planWriteFiles dir.toString #[{ relativePath := "sub/f.txt", content := "hi" }]
        check "planned UNCHANGED" (planned2.size == 1 && planned2[0]!.action == ApiTypes.Frontend.PlanExtract.ExtractAction.unchanged)
      finally
        rmDirRec dir

    it "rotates log files and truncates large prompt output" do
      let dir ← mkTmpDir "logger"
      try
        let cfg : ServerConfig := {
          host := "127.0.0.1", port := 0, stateDir := dir.toString,
          workspaceRoot := dir.toString, staticDir := dir.toString,
          exportsDir := dir.toString
        }
        let logger ← FileLogger.new cfg
        let rot : LogRotationConfig := { maxLines := 2, maxChars := 1000, maxBackups := 2 }
        let logPath := dir / "test.log"
        appendWithRotation logger logPath "line1\nline2\n" rot
        appendWithRotation logger logPath "line3\n" rot
        check "backup .1 created" (← (⟨s!"{logPath}.1"⟩ : System.FilePath).pathExists)
        let big := String.ofList (List.replicate 9000 'a')
        let trunc ← saveAndTruncateOutput "bash" big "t1"
        check "truncated" (trunc.length < big.length && trunc.contains "OUTPUT TRUNCATED")
      finally
        rmDirRec dir

def runnerSpec : Spec :=
  describe "server-runner" do
    it "runs echo and captures stdout" (show IO Unit from do
      let cancel ← Std.CancellationToken.new
      let cwd ← IO.Process.getCurrentDir
      let (r, _) ← runTask (mkExec 1 "echo hello-runner" 60) cwd.toString cancel
      check "exit 0" (r.exitCode == 0)
      check "stdout contains" (r.stdout.contains "hello-runner")
      check "not cancelled" (!r.cancelled))

    it "cancels a running process and its child process group" (show IO Unit from do
      let cancel ← Std.CancellationToken.new
      let cwd ← IO.Process.getCurrentDir
      cancelAfter 300 cancel
      let (r, _) ← runTask (mkExec 3 "echo start; sleep 30; echo after" 60) cwd.toString cancel
      check "cancelled" r.cancelled
      check "not timedOut" (!r.timedOut)
      check "captured partial stdout" (r.stdout.contains "start")
      check "did not reach after" (!r.stdout.contains "after"))

    it "writes, detects unchanged/update, and deletes files with normalized newlines" (show IO Unit from do
      let dir ← mkTmpDir "fs"
      try
        let cancel ← Std.CancellationToken.new
        let t1 ← mkWrite 4 "sub/x.txt" "hi  \r\n\n"
        let (r1, _) ← runTask t1 dir.toString cancel
        check "exit 0" (r1.exitCode == 0)
        check "CREATE output" (r1.stdout.startsWith "CREATE:")
        let content ← IO.FS.readFile (dir / "sub" / "x.txt")
        check "normalized content" (content == "hi\n")

        let (r2, _) ← runTask t1 dir.toString cancel
        check "UNCHANGED output" (r2.stdout.startsWith "UNCHANGED:")

        let t3 ← mkWrite 5 "sub/x.txt" "bye"
        let (r3, _) ← runTask t3 dir.toString cancel
        check "UPDATE output" (r3.stdout.startsWith "UPDATE:")

        let t4 ← mkDelete 6 "sub/x.txt"
        let (r4, _) ← runTask t4 dir.toString cancel
        check "DELETED output" (r4.stdout.startsWith "DELETED:")
        check "file removed" (!(← (dir / "sub" / "x.txt").pathExists))
      finally
        rmDirRec dir)

    it "pid lock enforces single instance and recovers from stale lock" (show IO Unit from do
      let dir ← mkTmpDir "pid"
      try
        let cfg : ServerConfig := {
          host := "127.0.0.1", port := 0, stateDir := dir.toString,
          workspaceRoot := dir.toString, staticDir := dir.toString,
          exportsDir := dir.toString
        }
        let first ← acquirePidLock cfg
        check "acquired" first.isNone
        let second ← acquirePidLock cfg
        let myPid ← IO.Process.getPID
        check "blocked by live pid" (second == some myPid.toNat)
        releasePidLock cfg
        check "lock removed" (!(← (pidFile cfg : System.FilePath).pathExists))
        IO.FS.writeFile (pidFile cfg) "99999999"
        let third ← acquirePidLock cfg
        check "stale lock overwritten" third.isNone
        releasePidLock cfg
      finally
        rmDirRec dir)

def e2eServerSpec : Spec :=
  describe "lean-tea-e2e-server" do
    it "serves static SPA, long-polls /api/state, handles /ws, Phase 1/2 REST, and Stop/Cancel" (show IO Unit from do
      let dir ← mkTmpDir "e2e_leantea"
      let staticDir := dir / "static"
      try
        IO.FS.createDirAll staticDir
        IO.FS.createDirAll (dir / "sub")
        IO.FS.writeFile (staticDir / "index.html") "<!doctype html><html><body>SPA</body></html>"
        IO.FS.writeFile (staticDir / "app.js") "console.log('ok');"

        withTestServer dir.toString staticDir.toString true fun srv => do
          -- 1. Health & Static SPA + SafePath traversal block
          let (hc, hbody) ← httpCall srv.port "GET" "/health"
          check "health 200" (hc == 200 && hbody.contains "true")

          let (sc, sbody) ← httpCall srv.port "GET" "/"
          check "static index 200" (sc == 200 && sbody.contains "SPA")

          let (jc, jbody) ← httpCall srv.port "GET" "/app.js"
          check "static app.js 200" (jc == 200 && jbody.contains "console.log")

          let (fc, fbody) ← httpCall srv.port "GET" "/some/client/route"
          check "SPA fallback 200" (fc == 200 && fbody.contains "SPA")

          let (tc, _) ← httpCall srv.port "GET" "/../settings.json"
          check "path traversal blocked (403)" (tc == 403)

          -- 2. WebSocket tab_connected (history turns MUST NOT auto-execute)
          let ws ← LeanTea.Net.WebSocket.connect s!"ws://127.0.0.1:{srv.port.toNat}/ws"
          let histMsg := Json.mkObj [
            ("event", .str "tab_connected"),
            ("tabId", .str "tab_e2e"),
            ("provider", .str "aistudio"),
            ("title", .str "E2E Tab"),
            ("turns", .arr #[Json.mkObj [
              ("id", .str "hist_1"),
              ("type", .str "ai_chat"),
              ("status", .str "completed"),
              ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```"),
              ("codeBlocks", .arr #[])
            ]])
          ]
          LeanTea.Net.WebSocket.sendText ws histMsg.compress
          let stAfterConnect ← waitUntilIdle srv.port 0
          check "tab registered" (stAfterConnect.tabs.size == 1 && stAfterConnect.tabs[0]!.tabId == "tab_e2e")
          check "history did not execute" (stAfterConnect.tasksCompleted == 0)

          -- 3. Long-polling /api/state?since=<ver> wakes immediately on state mutation
          let ver0 := stAfterConnect.version
          let pollTask ← IO.asTask (prio := .dedicated) (httpCall srv.port "GET" s!"/api/state?since={ver0}" none 10)
          Std.Async.Async.block (Std.Async.sleep (.ofNat 80))
          let tPollStart ← IO.monoMsNow
          let (ecCfg, _) ← httpCall srv.port "POST" "/api/config" (some "{\"stopOnError\":true,\"maxRpm\":22}")
          check "POST /api/config 200" (ecCfg == 200)
          let (pollCode, pollTxt) ← IO.ofExcept (← IO.wait pollTask)
          let dtPoll := (← IO.monoMsNow) - tPollStart
          check s!"long-poll 200 fast wakeup ({dtPoll}ms < 1500ms)" (pollCode == 200 && dtPoll < 1500)
          let pollJson ← IO.ofExcept (Json.parse pollTxt)
          let pollState ← IO.ofExcept (getStateOutNamed.codec.codec.decode pollJson)
          check "version bumped" (pollState.version > ver0)
          check "config updated" (pollState.serverConfig.stopOnError && pollState.serverConfig.maxRpm == 22)

          -- 4. Live tab_chat_update executes command & sends StatusRunningOut + SubmitPromptOut over WS
          let liveMsg := Json.mkObj [
            ("event", .str "tab_chat_update"),
            ("tabId", .str "tab_e2e"),
            ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"),
                ("type", .str "ai_chat"),
                ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "live_2"),
                ("type", .str "ai_chat"),
                ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho live_ws_ok\n```"),
                ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws liveMsg.compress
          let f1 ← LeanTea.Net.WebSocket.recvText ws
          let f2 ← LeanTea.Net.WebSocket.recvText ws
          check "WS received status running" (f1.contains "\"status\":\"running\"")
          check "WS received submit_prompt with live_ws_ok" (f2.contains "\"command\":\"submit_prompt\"" && f2.contains "live_ws_ok")
          let stAfterLive ← waitUntilIdle srv.port 1
          check "1 task completed" (stAfterLive.tasksCompleted == 1)

          -- 5. POST /api/tabs/execute-block + POST /api/tasks/cancel preserves stdout & suppresses AI reply
          let execBody := "{\"tabId\":\"tab_e2e\",\"blockId\":\"blk_cancel\",\"lang\":\"bash\",\"code\":\"echo before_stop; sleep 30; echo after_stop\",\"autoSubmit\":true}"
          let (exCode, _) ← httpCall srv.port "POST" "/api/tabs/execute-block" (some execBody)
          check "execute-block 200" (exCode == 200)
          let _ ← LeanTea.Net.WebSocket.recvText ws -- status running frame
          Std.Async.Async.block (Std.Async.sleep (.ofNat 250))

          let (canCode, canTxt) ← httpCall srv.port "POST" "/api/tasks/cancel" (some "{\"blockId\":\"blk_cancel\"}")
          check "cancel 200" (canCode == 200 && canTxt.contains "\"ok\":true")
          let stAfterCancel ← waitUntilIdle srv.port 2
          let cancelledRes? := stAfterCancel.codeResults.find? (·.blockId == "blk_cancel")
          check "cancelled CodeBlockResult recorded" (cancelledRes?.isSome)
          let cr := cancelledRes?.get!
          check "cancelled flag true" cr.cancelled
          check "captured partial stdout" (cr.output.contains "before_stop" && !cr.output.contains "after_stop")

          -- 6. Phase 2 REST endpoints: fs + prompt-queue + set-cwd + write-block
          let (ldCode, ldTxt) ← httpCall srv.port "POST" "/api/fs/list-dirs" (some "{\"tabId\":\"tab_e2e\",\"partial\":\"\"}")
          check "list-dirs 200" (ldCode == 200 && ldTxt.contains "sub/")
          let (peCode, peTxt) ← httpCall srv.port "POST" "/api/fs/plan-extract"
            (some "{\"tabId\":\"tab_e2e\",\"items\":[{\"relativePath\":\"sub/new.txt\",\"content\":\"abc\"}]}")
          check "plan-extract 200" (peCode == 200 && peTxt.contains "CREATE")
          let (aeCode, aeTxt) ← httpCall srv.port "POST" "/api/fs/apply-extract"
            (some "{\"tabId\":\"tab_e2e\",\"items\":[{\"relativePath\":\"sub/new.txt\",\"content\":\"abc\"}]}")
          check "apply-extract 200" (aeCode == 200 && aeTxt.contains "\"ok\":true")

          let (wbCode, _) ← httpCall srv.port "POST" "/api/tabs/write-block"
            (some "{\"tabId\":\"tab_e2e\",\"blockId\":\"blk_write\",\"path\":\"sub/wb.txt\",\"code\":\"hello write\"}")
          check "write-block 200" (wbCode == 200)
          let stAfterWrite ← waitUntilIdle srv.port 3
          let wbRes? := stAfterWrite.codeResults.find? (·.blockId == "blk_write")
          check "write-block result ok" (wbRes?.isSome && wbRes?.get!.ok)

          let (cwdCode, cwdTxt) ← httpCall srv.port "POST" "/api/tabs/set-cwd"
            (some "{\"tabId\":\"tab_e2e\",\"cwd\":\"sub\"}")
          check "set-cwd 200" (cwdCode == 200 && cwdTxt.contains "\"ok\":true")

          let (pqCode, _) ← httpCall srv.port "POST" "/api/prompt-queue/enqueue" (some "{\"tabId\":\"tab_e2e\",\"text\":\"queued hello\"}")
          check "enqueue-prompt 200" (pqCode == 200)
          let (pqcCode, _) ← httpCall srv.port "POST" "/api/prompt-queue/clear" (some "{\"tabId\":\"tab_e2e\"}")
          check "clear-prompt-queue 200" (pqcCode == 200)

          LeanTea.Net.WebSocket.close ws
      finally
        rmDirRec dir)

end ServerSpec
