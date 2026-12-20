module

public import Spec
public import Lean.Data.Json
public import Std.Async
public import Std.Async.TCP
public import LeanTea.Net.Server
public import LeanTea.Net.WebSocket
public import AiResponseParser
public import Common.CommandExec
public import TsJsonCodecExtra
public import ApiTypes.Extension.Envelope.In
public import ApiTypes.Extension.TabChatUpdate.In
public import ApiTypes.Extension.TabConnected.In
public import ApiTypes.Frontend.Envelope.In
public import ApiTypes.Frontend.Envelope.Out
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.SetServerConfig.In
public import Server.Runner
public import Server.Task
public import Server.Config
public import Server.PidLock
public import Server.State
public import Server.Worker
public import Server.WsRouter
public import Server.Http
public import Server.Settings
public import Server.RateLimiter
public import Server.PromptQueue
public import Server.FsOps
public import Server.Logger

@[expose] public section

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
open ApiTypes.Frontend.Envelope
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.SetServerConfig

namespace ServerSpec

def runnerTimeout : ValidMinutesDuration := ValidMinutesDuration.ofHours 1

def check (name : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError s!"{name}: assertion failed"

def nes (s : String) (h : s.toSlice.isEmpty = false) :
    NonEmpty.StringSlice.NonEmptyStringSlice :=
  ⟨s.toSlice, h⟩

def mkTmpDir (tag : String) : IO System.FilePath := do
  let pid ← IO.Process.getPID
  let ns ← IO.monoNanosNow
  let dir : System.FilePath := s!"/tmp/gb_spec_{tag}_{pid}_{ns}"
  IO.FS.createDirAll dir
  return dir

def rmDirRec (dir : System.FilePath) : IO Unit := do
  try
    IO.FS.removeDirAll dir
  catch _ => pure ()

def cancelAfter (ms : Nat) (tok : CancelToken) : IO Unit := do
  let _ ← IO.asTask (prio := .dedicated) (show IO Unit from do
    Std.Async.Async.block (Std.Async.sleep (.ofNat ms))
    tok.cancel)
  pure ()

def mkExec (id : Nat) (code : String) (timeoutSec : Nat := 60) : Server.Task :=
  let dur := (ValidMinutesDuration.parse? s!"{timeoutSec}s").getD (ValidMinutesDuration.ofHours 1)
  let codeNes := (NonEmpty.StringSlice.NonEmptyStringSlice.fromString? code).getD
    (nes "echo" (by simp))
  let cmd : ToolCommand := .core (.execute .bash codeNes dur)
  { Task.ofToolCommand id "t" cmd 1 with timeoutSec := timeoutSec }

def mkVp (path : String) : IO ValidFilePath :=
  match ValidFilePath.fromString? path with
  | some vp => pure vp
  | none => throw <| IO.userError s!"invalid test path: {path}"

def mkWrite (id : Nat) (path content : String) : IO Server.Task := do
  let vp ← mkVp path
  let cmd : ToolCommand := .ailib (.writeNewFile vp content false)
  return Task.ofToolCommand id "t" cmd 1

def mkDelete (id : Nat) (path : String) : IO Server.Task := do
  let vp ← mkVp path
  let cmd : ToolCommand := .core (.delete vp)
  return Task.ofToolCommand id "t" cmd 1

def httpCall (port : UInt16) (method path : String) (body : Option String := none)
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

structure TestServer where
  port : UInt16

def findBackendDir : IO System.FilePath := do
  for (marker, dir) in [
    ("./lakefile.toml", "."),
    ("backend/lakefile.toml", "backend")
  ] do
    if ← (marker : System.FilePath).pathExists then
      return ⟨dir⟩
  throw <| IO.userError "backend Lake project not found (expected lakefile.toml)"

def withTestServer (workspace : String) (staticDir : String := workspace)
    (body : TestServer → IO Unit) : IO Unit := do
  IO.FS.writeFile (s!"{workspace}/settings.json") "{\"defaultTimeout\":30}"
  let backendDir ← findBackendDir
  -- Use a process/time-derived port so this test cannot hit a developer's
  -- already-running server (or another concurrent spec process).
  let pid ← IO.Process.getPID
  let nanos ← IO.monoNanosNow
  let port := UInt16.ofNat (20000 + ((pid.toNat + nanos) % 40000))
  let args := #[
    "--host", "127.0.0.1",
    "--port", toString port.toNat,
    "--state-dir", workspace,
    "--workspace", workspace,
    "--static-dir", staticDir,
    "--exports-dir", s!"{workspace}/exports",
    "--settings-path", s!"{workspace}/settings.json"
  ]
  let binPath := backendDir / ".lake" / "build" / "bin" / "server"
  let child ← IO.Process.spawn {
    cmd := binPath.toString
    args := args
    cwd := some backendDir
    setsid := true
    stdin := .null
    stdout := .null
    stderr := .null
  }
  try
    let mut ready := false
    for _ in [:40] do
      if let some exitCode ← child.tryWait then
        throw <| IO.userError s!"Test server exited before becoming healthy (exit={exitCode}, port={port})"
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

def sendUi (uiWs : LeanTea.Net.WebSocket.Conn) (msg : FrontendWsIn) : IO Unit := do
  let txt := (Codec.encodeRaw frontendWsInNamed.codec.codec msg).compress
  LeanTea.Net.WebSocket.sendText uiWs txt

def recvUiMsg (uiWs : LeanTea.Net.WebSocket.Conn) : IO FrontendWsOut := do
  let txt ← LeanTea.Net.WebSocket.recvText uiWs
  let j ← IO.ofExcept (Json.parse txt)
  match frontendWsOutNamed.codec.codec.decode j with
  | .ok m => return m
  | .error e => throw <| IO.userError s!"Failed decoding FrontendWsOut: {e}\n{txt}"

partial def recvUiUntil (uiWs : LeanTea.Net.WebSocket.Conn)
    (pred : FrontendWsOut → Option α) (maxMsgs : Nat := 30) : IO α := do
  match maxMsgs with
  | 0 => throw <| IO.userError "Timed out waiting for matching FrontendWsOut event"
  | n + 1 =>
    let msg ← recvUiMsg uiWs
    match pred msg with
    | some a => return a
    | none => recvUiUntil uiWs pred n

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
        batchFailurePolicy := some .stopAll
        maxRpm := some 30
        promptQueue := some { delayMs := some 250 }
        defaultTimeout := none
      }
      let j := Codec.encodeRaw setServerConfigInNamed.codec.codec inp
      let dec ← IO.ofExcept (setServerConfigInNamed.codec.codec.decode j)
      check "batchFailurePolicy" (dec.batchFailurePolicy == some BatchFailurePolicy.stopAll)
      check "maxRpm" (dec.maxRpm == some 30)
      check "promptQueue delayMs" ((dec.promptQueue.bind (·.delayMs)) == some 250)

def commonExecSpec : Spec :=
  describe "common-command-exec" do
    it "extracts executable items and runs dry-run cd/write/execute/delete" do
      let dir ← mkTmpDir "common_exec"
      try
        let md := "CD sub\nWRITE a.txt\n```txt\nhello\n```\nEXECUTE\n```bash\necho ok\n```\nDELETE a.txt"
        let items := Common.extractExecutableItems (AiResponseParser.parseResponseWithDefault runnerTimeout md)
        let cmds := items.filterMap fun | Common.ExtractedItem.command c => some c | _ => none
        check "4 commands extracted" (cmds.length == 4)
        let mut cwd : System.FilePath := dir
        let mut outs : Array String := #[]
        for c in cmds do
          let (r, nextCwd?) ← Common.runToolCommand c cwd none true
          check "dry-run exit 0" (r.exitCode == 0)
          outs := outs.push r.stdout
          if let some nc := nextCwd? then cwd := nc
        check "four dry-run outputs" (match outs.toList with
          | [cdOut, writeOut, execOut, deleteOut] =>
            cdOut.startsWith "[DRY-RUN] CD" && writeOut.startsWith "[DRY-RUN] WRITE" &&
              execOut.startsWith "[DRY-RUN] EXECUTE" && deleteOut.startsWith "[DRY-RUN] DELETE"
          | _ => false)
      finally
        rmDirRec dir

    it "executes native showLines (including toLine=0 EOF), replaceText, insertAfter, and dry-run git" do
      let dir ← mkTmpDir "ailib_native"
      try
        IO.FS.writeFile (dir / "demo.txt") "alpha\nbeta\ngamma\n"
        let some vp := AiResponseParser.ValidFilePath.fromString? "demo.txt"
          | throw <| IO.userError "invalid demo.txt path"
        let (rShow, _) ← Common.runToolCommand (.ailib (.showLines vp 1 0 true)) dir
        check "showLines exit 0" (rShow.exitCode == 0)
        check "showLines numbered EOF" (rShow.stdout.contains "1: alpha" && rShow.stdout.contains "3: gamma")

        let some pat := NonEmpty.String.NonEmptyString.fromString? "beta"
          | throw <| IO.userError "invalid pat"
        let (rRep, _) ← Common.runToolCommand (.ailib (.replaceText vp pat "BETA" 1)) dir
        check "replaceText exit 0" (rRep.exitCode == 0)

        let some anc := NonEmpty.String.NonEmptyString.fromString? "BETA"
          | throw <| IO.userError "invalid anc"
        let some ins := NonEmpty.String.NonEmptyString.fromString? "\ndelta"
          | throw <| IO.userError "invalid ins"
        let (rIns, _) ← Common.runToolCommand (.ailib (.insertAfter vp anc ins)) dir
        check "insertAfter exit 0" (rIns.exitCode == 0)

        let (rShow2, _) ← Common.runToolCommand (.ailib (.showLines vp 1 0 false)) dir
        check "updated content" (rShow2.stdout.contains "BETA\ndelta\ngamma")

        let (rGit, _) ← Common.runToolCommand (.ailib (.git ["status", "--short"])) dir none true
        check "git dry-run exit 0" (rGit.exitCode == 0 && rGit.stdout == "[DRY-RUN] git")
      finally
        rmDirRec dir

def phase2ModulesSpec : Spec :=
  describe "server-phase2-modules" do
    it "rejects settings-file flags in parseCli and parses turns on server" do
      check "rejects --stop-on-error" (match parseCli ["--stop-on-error"] with | .error _ => true | .ok _ => false)
      check "rejects --max-rpm" (match parseCli ["--max-rpm", "10"] with | .error _ => true | .ok _ => false)
      let parsed := parseTurnToDto runnerTimeout {
        id := "t_parse"
        type := .aiChat
        status := .completed
        chatContent := some "Hello\n\nWRITE a.txt\n```txt\nhi\n```\n\nEXECUTE\n```bash\necho 1\n```"
        codeBlocks := #[]
      }
      check "parsed 2 batch commands" (parsed.batchCommandCount == 2)
      check "parsed 1 extractable file" (parsed.extractableFileCount == 1)
      check "parsed 3 segments" (parsed.segments.size == 3)

    it "persists and patches Settings with default maxRpm = 15" do
      let dir ← mkTmpDir "settings"
      try
        let cfg : ServerConfig := {
          host := "127.0.0.1", port := 0, stateDir := dir.toString,
          workspaceRoot := dir.toString, staticDir := dir.toString,
          exportsDir := dir.toString, settingsPath := some s!"{dir}/settings.json"
        }
        IO.FS.writeFile s!"{dir}/settings.json" "{\"defaultTimeout\":30}"
        let s0 ← loadSettings cfg
        check "loads configured timeout" (s0.defaultTimeout.minutes == 30)
        check "default maxRpm 15" (s0.maxRpm == 15)
        check "default batch failure policy" (s0.batchFailurePolicy == BatchFailurePolicy.continueAll)
        let s1 ← patchAndSaveSettings cfg s0 { batchFailurePolicy := some .stopAll, maxRpm := some 25, defaultTimeout := none }
        check "patched" (s1.batchFailurePolicy == BatchFailurePolicy.stopAll && s1.maxRpm == 25)
        let s2 ← loadSettings cfg
        check "reloaded from disk" (s2.batchFailurePolicy == BatchFailurePolicy.stopAll && s2.maxRpm == 25)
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
      let baseTab : TabState := { tabId := "t1", cwd := "/tmp", timeoutOverride := none, promptQueue := #[item] }
      let cfg : PromptQueueConfig := {}
      check "sends single when idle" (decideQueueDrain runnerTimeout baseTab cfg false == DrainDecision.sendSingle item)
      check "skips when printing" (decideQueueDrain runnerTimeout { baseTab with isPrinting := true } cfg false == DrainDecision.skip)
      check "skips when active batch" (decideQueueDrain runnerTimeout baseTab cfg true == DrainDecision.skip)
      check "skips on error when pauseOnError" (decideQueueDrain runnerTimeout { baseTab with lastCommandFailed := true } cfg false == DrainDecision.skip)
      let item2 : QueuedPromptItem := { id := "2", text := "two", createdAt := "2026-01-01 00:00:01" }
      let multiTab := { baseTab with promptQueue := #[item, item2] }
      match decideQueueDrain runnerTimeout multiTab { cfg with combineAll := true } false with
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
        check "planned CREATE" (match planned.toList with
          | [item] => item.action == ApiTypes.Frontend.PlanExtract.ExtractAction.create &&
            item.normalizedNewContent == "hi\n"
          | _ => false)
        let applied ← applyWriteFiles dir.toString #[{ relativePath := "sub/f.txt", content := "hi  \r\n" }]
        check "applied ok" (match applied.toList with | [item] => item.ok | _ => false)
        let planned2 ← planWriteFiles dir.toString #[{ relativePath := "sub/f.txt", content := "hi" }]
        check "planned UNCHANGED" (match planned2.toList with
          | [item] => item.action == ApiTypes.Frontend.PlanExtract.ExtractAction.unchanged
          | _ => false)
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
    it "serves static SPA, /ws extension, /ui WS subscriptions, and Stop/Cancel" (show IO Unit from do
      let dir ← mkTmpDir "e2e_leantea"
      let staticDir := dir / "static"
      try
        IO.FS.createDirAll staticDir
        IO.FS.createDirAll (dir / "sub")
        IO.FS.writeFile (staticDir / "index.html") "<!doctype html><html><body>SPA</body></html>"
        IO.FS.writeFile (staticDir / "app.js") "console.log('ok');"

        withTestServer dir.toString staticDir.toString fun srv => do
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

          -- 2. Connect /ui WebSocket and receive initial chatsStateSnapshot
          let uiWs ← LeanTea.Net.WebSocket.connect s!"ws://127.0.0.1:{srv.port.toNat}/ui"
          let snap ← recvUiUntil uiWs fun
            | .chatsStateSnapshot s => some s
            | _ => none
          check "initial snapshot empty tabs" (snap.tabs.isEmpty)
          let baselineTasksCompleted := snap.tasksCompleted

          -- 3. WebSocket /ws tab_connected pushes chatCreated with server-parsed turns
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
              ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
              ("codeBlocks", .arr #[])
            ]])
          ]
          LeanTea.Net.WebSocket.sendText ws histMsg.compress
          let createdChat ← recvUiUntil uiWs fun
            | .chatCreated c => if c.tabId == "tab_e2e" then some c else none
            | _ => none
          check "ui received chatCreated" (createdChat.tabId == "tab_e2e")
          check "server parsed turns included" (match createdChat.parsedTurns.toList with
            | [turn] => turn.extractableFileCount == 1
            | _ => false)

          -- 4. /ui setServerConfig pushes settingsUpdated
          sendUi uiWs (.setServerConfig { batchFailurePolicy := some .stopAll, maxRpm := some 22, defaultTimeout := none })
          let cfgUpdated ← recvUiUntil uiWs fun
            | .settingsUpdated c => some c
            | _ => none
          check "config updated via /ui WS" (cfgUpdated.batchFailurePolicy == BatchFailurePolicy.stopAll && cfgUpdated.maxRpm == 22)

          -- 5. Live tab_chat_update executes command & sends StatusRunningOut + SubmitPromptOut over /ws
          let liveMsg := Json.mkObj [
            ("event", .str "tab_chat_update"),
            ("tabId", .str "tab_e2e"),
            ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"),
                ("type", .str "ai_chat"),
                ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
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
          let tu1 ← recvUiUntil uiWs fun
            | .taskUpdated t => if t.queueDepth == 0 then some t else none
            | _ => none
          check "exactly one new task completed via /ui subscription"
            (tu1.tasksCompleted == baselineTasksCompleted + 1)

          -- 6. Auto-executed WRITE-only batches report their result to the AI.
          let writeOnlyMsg := Json.mkObj [
            ("event", .str "tab_chat_update"),
            ("tabId", .str "tab_e2e"),
            ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "live_2"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho live_ws_ok\n```"), ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "write_only"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```tool_calls\n[{\"name\":\"write_new_file\",\"arguments\":{\"path\":\"sub/only-write.txt\",\"content\":\"created\"}}]\n```"),
                ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws writeOnlyMsg.compress
          let writeFrame1 ← LeanTea.Net.WebSocket.recvText ws
          let writeFrame2 ← LeanTea.Net.WebSocket.recvText ws
          let writeReply := if writeFrame1.contains "submit_prompt" then writeFrame1 else writeFrame2
          check "write-only Auto-Exec submits success output" (writeReply.contains "submit_prompt" && writeReply.contains "OK (WRITE)" && writeReply.contains "CREATE:")
          check "write-only Auto-Exec created file" ((← IO.FS.readFile (dir / "sub" / "only-write.txt")) == "created\n")

          -- 7. Malformed calls are reported to the AI; a subsequent turn still auto-executes.
          let invalidCallMsg := Json.mkObj [
            ("event", .str "tab_chat_update"), ("tabId", .str "tab_e2e"), ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "live_2"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho live_ws_ok\n```"), ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "write_only"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```tool_calls\n[{\"name\":\"write_new_file\",\"arguments\":{\"path\":\"sub/only-write.txt\",\"content\":\"created\"}}]\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "invalid_call"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```tool_calls\n[{\"name\":\"edit_file\", {\"path\":\"f.txt\",\"old_string\":\"before\",\"new_string\":\"after\"}}]\n```"),
                ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws invalidCallMsg.compress
          let invalidReply ← LeanTea.Net.WebSocket.recvText ws
          check "invalid tool call is reported" (invalidReply.contains "submit_prompt" && invalidReply.contains "Malformed tool_calls JSON")

          let afterInvalidMsg := Json.mkObj [
            ("event", .str "tab_chat_update"), ("tabId", .str "tab_e2e"), ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "live_2"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho live_ws_ok\n```"), ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "write_only"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```tool_calls\n[{\"name\":\"write_new_file\",\"arguments\":{\"path\":\"sub/only-write.txt\",\"content\":\"created\"}}]\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "invalid_call"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```tool_calls\n[{\"name\":\"edit_file\", {\"path\":\"f.txt\",\"old_string\":\"before\",\"new_string\":\"after\"}}]\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "after_invalid"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho continued_after_invalid\n```"), ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws afterInvalidMsg.compress
          let continuedFrame1 ← LeanTea.Net.WebSocket.recvText ws
          let continuedFrame2 ← LeanTea.Net.WebSocket.recvText ws
          check "Auto-Exec continues on the next AI turn" ((continuedFrame1 ++ continuedFrame2).contains "continued_after_invalid")

          -- 8. /ui executeBlock + cancelTask preserves stdout & suppresses AI reply
          let cancelTurnMsg := Json.mkObj [
            ("event", .str "tab_chat_update"),
            ("tabId", .str "tab_e2e"),
            ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"),
                ("type", .str "ai_chat"),
                ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "turn_cancel"),
                ("type", .str "ai_chat"),
                ("status", .str "completed"),
                ("chatContent", .str "```bash\necho before_stop; sleep 30; echo after_stop\n```"),
                ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws cancelTurnMsg.compress
          let _ ← recvUiUntil uiWs fun
            | .chatUpdated c => if c.turns.any (·.id == "turn_cancel") then some c else none
            | _ => none
          sendUi uiWs (.executeBlock {
            tabId := "tab_e2e", turnId := "turn_cancel", blockId := "turn_cancel_seg_0",
            autoSubmit := true
          })
          let _ ← LeanTea.Net.WebSocket.recvText ws -- status running frame
          Std.Async.Async.block (Std.Async.sleep (.ofNat 250))

          sendUi uiWs (.cancelTask { blockId := some "turn_cancel_seg_0" })
          let cr ← recvUiUntil uiWs fun
            | .codeResultUpdated r => if r.blockId == "turn_cancel_seg_0" then some r else none
            | _ => none
          check "cancelled flag true" cr.cancelled
          check "captured partial stdout" (cr.output.contains "before_stop" && !cr.output.contains "after_stop")

          -- 7. /ui Phase 2 commands: listDirs, planExtract (turnId), applyExtract, writeBlock, setCwd, enqueue/clear
          sendUi uiWs (.listDirs { tabId := "tab_e2e", partialPath := "" })
          let dirsRes ← recvUiUntil uiWs fun
            | .dirsResult d => some d
            | _ => none
          check "list-dirs contains sub/" (dirsRes.dirs.any (· == "sub/"))

          sendUi uiWs (.planExtract { tabId := "tab_e2e", turnId := "hist_1" })
          let planRes ← recvUiUntil uiWs fun
            | .extractPlan p => some p
            | _ => none
          check "plan-extract extracted sub/new.txt" (match planRes.items.toList with
            | [item] => item.relativePath == "sub/new.txt"
            | _ => false)

          sendUi uiWs (.applyExtract {
            tabId := "tab_e2e",
            items := #[{ relativePath := "sub/new.txt", content := "abc" }]
          })
          let applyRes ← recvUiUntil uiWs fun
            | .extractApplied a => some a
            | _ => none
          check "apply-extract ok" (match applyRes.results.toList with
            | [item] => item.ok
            | _ => false)

          sendUi uiWs (.writeBlock {
            tabId := "tab_e2e", blockId := "blk_write", path := "sub/wb.txt", code := "hello write"
          })
          let wbRes ← recvUiUntil uiWs fun
            | .codeResultUpdated r => if r.blockId == "blk_write" then some r else none
            | _ => none
          check "write-block result ok" wbRes.ok

          sendUi uiWs (.setCwd { tabId := "tab_e2e", cwd := "sub" })
          let cwdRes ← recvUiUntil uiWs fun
            | .cwdResult c => some c
            | _ => none
          check "set-cwd ok" cwdRes.ok

          sendUi uiWs (.enqueuePrompt { tabId := "tab_e2e", text := "queued hello" })
          let qEnq ← recvUiUntil uiWs fun
            | .chatUpdated c => if c.promptQueue.size == 1 then some c else none
            | _ => none
          check "enqueue-prompt updated chat" (qEnq.promptQueue.size == 1)

          sendUi uiWs (.clearPromptQueue { tabId := "tab_e2e" })
          let qClr ← recvUiUntil uiWs fun
            | .chatUpdated c => if c.promptQueue.isEmpty then some c else none
            | _ => none
          check "clear-prompt-queue updated chat" (qClr.promptQueue.isEmpty)

          -- 9. A plain AI response without tool calls must NOT disable auto-execute,
          --    and a subsequent command turn must still auto-execute.
          let plainTurnMsg := Json.mkObj [
            ("event", .str "tab_chat_update"), ("tabId", .str "tab_e2e"), ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "turn_cancel"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```bash\necho before_stop; sleep 30; echo after_stop\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "plain_turn"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "Just a plain answer with no commands."), ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws plainTurnMsg.compress
          let plainUpdated ← recvUiUntil uiWs fun
            | .chatUpdated c => if c.turns.any (·.id == "plain_turn") then some c else none
            | _ => none
          check "plain response keeps auto-execute on" plainUpdated.autoExecute

          let afterPlainMsg := Json.mkObj [
            ("event", .str "tab_chat_update"), ("tabId", .str "tab_e2e"), ("isPrinting", .bool false),
            ("turns", .arr #[
              Json.mkObj [
                ("id", .str "hist_1"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho should_not_autorun\n```\n\nWRITE sub/new.txt\n```txt\nabc\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "turn_cancel"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "```bash\necho before_stop; sleep 30; echo after_stop\n```"),
                ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "plain_turn"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "Just a plain answer with no commands."), ("codeBlocks", .arr #[])
              ],
              Json.mkObj [
                ("id", .str "after_plain"), ("type", .str "ai_chat"), ("status", .str "completed"),
                ("chatContent", .str "EXECUTE\n```bash\necho autoexec_still_on\n```"), ("codeBlocks", .arr #[])
              ]
            ])
          ]
          LeanTea.Net.WebSocket.sendText ws afterPlainMsg.compress
          let mut apFrames : List String := []
          for _ in [0:8] do
            if apFrames.any (·.contains "autoexec_still_on") then break
            apFrames := (← LeanTea.Net.WebSocket.recvText ws) :: apFrames
          let apAll := apFrames.foldl (· ++ ·) ""
          check "auto-exec still runs after plain response"
            (apAll.contains "submit_prompt" && apAll.contains "autoexec_still_on")

          LeanTea.Net.WebSocket.close uiWs
          LeanTea.Net.WebSocket.close ws
      finally
        rmDirRec dir)
    it "formats tool_calls cleanly and extracts typed commands by segment id" (show IO Unit from do
      let turn : ApiTypes.Common.Turn.ExtractedTurn := {
        id := "t_tc"
        type := .aiChat
        status := .completed
        chatContent := some "```tool_calls\n[{\"name\":\"git\",\"arguments\":{\"args\":[\"status\",\"--short\"]}},{\"name\":\"read_file\",\"arguments\":{\"path\":\"justfile\",\"numbered\":true}}]\n```"
      }
      let dto := Server.parseTurnToDto runnerTimeout turn
      match dto.segments.toList with
      | [seg] =>
        check "parsed 1 tool_calls segment" (seg.kind == .toolCalls)
        check "formats ailib.git and ailib.show_lines cleanly" (seg.text.contains "ailib.git" && seg.text.contains "ailib.show_lines" && !seg.text.contains "ailib tool command")
        let cmds? := Server.extractTurnSegmentCommands runnerTimeout turn seg.id
        check "extracts 2 typed ToolCommands without re-parsing display text" (match cmds? with | some arr => arr.size == 2 | none => false)
      | _ => check "parsed 1 tool_calls segment" false)

end ServerSpec
