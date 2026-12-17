import Lean.Data.Json
import LeanTea.Net.Http
import LeanTea.Net.SafePath
import TsJsonCodecExtra
import ApiTypes.Frontend.GetState.Out
import ApiTypes.Frontend.SetCwd.In
import ApiTypes.Frontend.SetCwd.Out
import ApiTypes.Frontend.SetAutoExecute.In
import ApiTypes.Frontend.SetAutoExecute.Out
import ApiTypes.Frontend.ExecuteBlock.In
import ApiTypes.Frontend.ExecuteBlock.Out
import ApiTypes.Frontend.WriteBlock.In
import ApiTypes.Frontend.WriteBlock.Out
import ApiTypes.Frontend.RunTurnCommands.In
import ApiTypes.Frontend.RunTurnCommands.Out
import ApiTypes.Frontend.EditTurn.In
import ApiTypes.Frontend.EditTurn.Out
import ApiTypes.Frontend.SelectVariant.In
import ApiTypes.Frontend.SelectVariant.Out
import ApiTypes.Frontend.SubmitPrompt.In
import ApiTypes.Frontend.SubmitPrompt.Out
import ApiTypes.Frontend.ExportTab.In
import ApiTypes.Frontend.ExportTab.Out
import ApiTypes.Frontend.CancelTask.In
import ApiTypes.Frontend.CancelTask.Out
import ApiTypes.Frontend.ListDirs.In
import ApiTypes.Frontend.ListDirs.Out
import ApiTypes.Frontend.PlanExtract.In
import ApiTypes.Frontend.PlanExtract.Out
import ApiTypes.Frontend.ApplyExtract.In
import ApiTypes.Frontend.ApplyExtract.Out
import ApiTypes.Frontend.EnqueuePrompt.In
import ApiTypes.Frontend.EnqueuePrompt.Out
import ApiTypes.Frontend.RemoveQueuedPrompt.In
import ApiTypes.Frontend.RemoveQueuedPrompt.Out
import ApiTypes.Frontend.UpdateQueuedPrompt.In
import ApiTypes.Frontend.UpdateQueuedPrompt.Out
import ApiTypes.Frontend.ClearPromptQueue.In
import ApiTypes.Frontend.ClearPromptQueue.Out
import ApiTypes.Frontend.MoveQueuedPrompt.In
import ApiTypes.Frontend.MoveQueuedPrompt.Out
import ApiTypes.Frontend.SendQueuedPromptNow.In
import ApiTypes.Frontend.SendQueuedPromptNow.Out
import ApiTypes.Frontend.SetServerConfig.In
import ApiTypes.Frontend.SetServerConfig.Out
import Common.Exec
import Server.State
import Server.Queue
import Server.Settings
import Server.FsOps
import Server.TabDispatch
import Server.PromptQueue

namespace Server

open Lean
open LeanTea.Net
open LeanTea.Net.Http
open TsJsonCodecExtra
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.SetCwd
open ApiTypes.Frontend.SetAutoExecute
open ApiTypes.Frontend.ExecuteBlock
open ApiTypes.Frontend.WriteBlock
open ApiTypes.Frontend.RunTurnCommands
open ApiTypes.Frontend.EditTurn
open ApiTypes.Frontend.SelectVariant
open ApiTypes.Frontend.SubmitPrompt
open ApiTypes.Frontend.ExportTab
open ApiTypes.Frontend.CancelTask
open ApiTypes.Frontend.ListDirs
open ApiTypes.Frontend.PlanExtract
open ApiTypes.Frontend.ApplyExtract
open ApiTypes.Frontend.EnqueuePrompt
open ApiTypes.Frontend.RemoveQueuedPrompt
open ApiTypes.Frontend.UpdateQueuedPrompt
open ApiTypes.Frontend.ClearPromptQueue
open ApiTypes.Frontend.MoveQueuedPrompt
open ApiTypes.Frontend.SendQueuedPromptNow
open ApiTypes.Frontend.SetServerConfig

private def withCors (r : Response) : Response :=
  r.setHeader! "access-control-allow-origin" "*"
   |>.setHeader! "access-control-allow-methods" "GET, POST, OPTIONS"
   |>.setHeader! "access-control-allow-headers" "Content-Type"

private def jsonResp {α : Type} (status : Nat) (c : TsNamedCodec α) (val : α) : Response :=
  withCors (Response.json status (Codec.encodeRaw c.codec.codec val))

private def decodeBody {α : Type} (req : Request) (c : TsNamedCodec α) : Except String α := do
  let bodyStr := match String.fromUTF8? req.body with
    | some s => s
    | none => String.fromUTF8Lossy req.body
  let j ← Json.parse bodyStr
  match c.codec.codec.decode j with
  | .ok v => .ok v
  | .error e => .error (toString e)

private def queryParam? (query key : String) : Option String :=
  if query.isEmpty then none
  else
    let pref := key ++ "="
    (query.splitOn "&").findSome? fun part =>
      if part.startsWith pref then some (part.drop pref.length).toString else none

private def handleCancel (rt : RuntimeState) (inp : CancelTaskIn) : IO CancelTaskOut := do
  -- 1. If a matching pending task exists in the queue, drop it & record cancelled CodeBlockResult
  let droppedPending ← rt.queue.atomically do
    let (q', dropped) := cancelPendingMatching (← get) inp.taskId inp.blockId
    set q'
    return dropped
  let mut cancelledId? : Option Nat := none
  for dt in droppedPending do
    cancelledId? := some dt.id
    rt.removeRunningBlock dt.blockId?
    if let some bid := dt.blockId? then
      rt.upsertCodeResult {
        tabId := dt.tabId
        blockId := bid
        action := dt.action
        ok := false
        exitCode := 130
        timedOut := false
        cancelled := true
        output := ""
        lang := dt.langLabel
        path := dt.displayPath
        formattedReply := none
      }
    let _ ← rt.batchTrackers.atomically do
      let list ← get
      set (list.map fun (bId, tr) =>
        if bId == dt.batchId then (bId, { tr with completedCount := tr.completedCount + 1, cancelled := true })
        else (bId, tr))

  -- 2. Check currently running task
  let curTask? ← rt.currentTask.atomically get
  let cancels ← rt.cancels.atomically get
  let targetRunning? : Option (Nat × CancelToken) :=
    match inp.taskId with
    | some tid => cancels.find? (fun p => p.1 == tid)
    | none =>
      match inp.blockId with
      | some _ =>
        match curTask? with
        | some ct => cancels.find? (fun p => p.1 == ct.taskId)
        | none => none
      | none =>
        match curTask? with
        | some ct => cancels.find? (fun p => p.1 == ct.taskId)
        | none => cancels.head?

  let matchesBlock : Bool ← match inp.blockId, curTask? with
    | some bid, some ct =>
      let trs ← rt.batchTrackers.atomically get
      pure <| trs.any fun (_, tr) => tr.tabId == ct.tabId && tr.blockId? == some bid
    | none, _ => pure true
    | some _, none => pure false

  if matchesBlock then
    if let some (tid, tok) := targetRunning? then
      cancelledId? := some tid
      rt.cancelledTaskIds.atomically (modify (tid :: ·))
      tok.cancel

  if cancelledId?.isSome then
    rt.bumpVersion
    return { ok := true, cancelledTaskId := cancelledId? }
  else
    return { ok := false, cancelledTaskId := none }

private def mimeTypeFor (path : String) : String :=
  if path.endsWith ".html" then "text/html; charset=utf-8"
  else if path.endsWith ".js" || path.endsWith ".mjs" then "application/javascript; charset=utf-8"
  else if path.endsWith ".css" then "text/css; charset=utf-8"
  else if path.endsWith ".json" then "application/json; charset=utf-8"
  else if path.endsWith ".svg" then "image/svg+xml"
  else if path.endsWith ".png" then "image/png"
  else if path.endsWith ".jpg" || path.endsWith ".jpeg" then "image/jpeg"
  else if path.endsWith ".ico" then "image/x-icon"
  else if path.endsWith ".woff2" then "font/woff2"
  else if path.endsWith ".woff" then "font/woff"
  else if path.endsWith ".txt" then "text/plain; charset=utf-8"
  else "application/octet-stream"

private def hasFileExtension (path : String) : Bool :=
  match (path.splitOn "/").reverse.head? with
  | some seg => (seg.splitOn ".").length > 1
  | none => false

private def serveStatic (cfg : ServerConfig) (reqPath : String) : IO Response := do
  let relPath :=
    if reqPath == "/" || reqPath.isEmpty then "index.html"
    else if reqPath.startsWith "/" then (reqPath.drop 1).toString
    else reqPath
  match SafePath.under cfg.staticDir relPath with
  | .error _ => return Response.text 403 "Forbidden\n"
  | .ok sp =>
    let fp : System.FilePath := ⟨sp.value⟩
    let existsFile ← do
      if (← fp.pathExists) && !(← fp.isDir) then pure (some fp)
      else if !hasFileExtension reqPath then
        match SafePath.under cfg.staticDir "index.html" with
        | .ok idx =>
          let idxFp : System.FilePath := ⟨idx.value⟩
          if (← idxFp.pathExists) && !(← idxFp.isDir) then pure (some idxFp) else pure none
        | .error _ => pure none
      else pure none
    match existsFile with
    | none => return Response.notFound
    | some file =>
      let bytes ← IO.FS.readBinFile file
      return {
        status := 200
        headers := #[("content-type", mimeTypeFor file.toString)]
        body := bytes
      }

private def postJson {α β : Type} (req : Request) (inC : TsNamedCodec α) (outC : TsNamedCodec β)
    (f : α → IO β) : IO Response := do
  match decodeBody req inC with
  | .error msg => return withCors (Response.jsonError 400 msg)
  | .ok inp =>
    let out ← f inp
    return jsonResp 200 outC out

def httpHandler (rt : RuntimeState) : Handler := fun req => do
  if req.method == "OPTIONS" then
    return withCors { status := 204 }

  if req.method == "GET" && req.path == "/health" then
    return withCors (Response.json 200 (Json.mkObj [("ok", Json.bool true)]))

  if req.method == "GET" && req.path == "/api/state" then
    let since := (queryParam? req.query "since").bind (·.toNat?) |>.getD 0
    let stateOut ← rt.waitForUpdate since
    return jsonResp 200 getStateOutNamed stateOut

  if req.method == "POST" then
    return ← match req.path with
    | "/api/tabs/set-cwd" =>
      postJson req setCwdInNamed setCwdOutNamed fun inp => do
        let some t ← rt.getTab? inp.tabId
          | return { ok := false, tabId := inp.tabId, cwd := "", error := "Tab not found" }
        let target := inp.cwd.trimAscii.copy
        match ← Common.execCd ⟨t.cwd⟩ target with
        | .ok resolved =>
          let nextCwd := resolved.toString
          discard <| rt.modifyTab inp.tabId fun cur => { cur with cwd := nextCwd }
          let curSettings ← rt.settings.atomically get
          let nextSettings ← patchAndSaveSettings rt.config curSettings { cwd := some nextCwd }
          rt.settings.atomically (set nextSettings)
          rt.addLog s!"[{inp.tabId}] pwd -> {nextCwd}" .info
          return { ok := true, tabId := inp.tabId, cwd := nextCwd, error := "" }
        | .error msg =>
          rt.addLog s!"[{inp.tabId}] cd failed: {msg}" .error
          return { ok := false, tabId := inp.tabId, cwd := t.cwd, error := msg }

    | "/api/tabs/set-auto-execute" =>
      postJson req setAutoExecuteInNamed setAutoExecuteOutNamed fun inp => do
        let some _ ← rt.getTab? inp.tabId | return { ok := false }
        discard <| rt.modifyTab inp.tabId fun cur => { cur with autoExecute := inp.autoExecute }
        let curSettings ← rt.settings.atomically get
        let nextSettings ← patchAndSaveSettings rt.config curSettings { autoExecute := some inp.autoExecute }
        rt.settings.atomically (set nextSettings)
        rt.addLog s!"[{inp.tabId}] Auto-execute {if inp.autoExecute then "enabled" else "paused"}" .info
        if inp.autoExecute then
          checkAndDispatchSettledTurns rt inp.tabId
        rt.bumpVersion
        return { ok := true }

    | "/api/tabs/execute-block" =>
      postJson req executeBlockInNamed executeBlockOutNamed fun inp => do
        let some _ ← rt.getTab? inp.tabId | return { ok := false, error := some "Tab not found" }
        match ← dispatchCodeBlockExecution rt inp.tabId inp.blockId inp.lang inp.code inp.autoSubmit with
        | .ok () => return { ok := true, error := none }
        | .error err =>
          rt.upsertCodeResult {
            tabId := inp.tabId
            blockId := inp.blockId
            action := .execute
            ok := false
            exitCode := 1
            timedOut := false
            cancelled := false
            output := err
            lang := inp.lang
            path := ""
            formattedReply := none
          }
          rt.bumpVersion
          return { ok := false, error := some err }

    | "/api/tabs/write-block" =>
      postJson req writeBlockInNamed writeBlockOutNamed fun inp => do
        let some _ ← rt.getTab? inp.tabId | return { ok := false, error := some "Tab not found" }
        match ← dispatchCodeBlockWrite rt inp.tabId inp.blockId inp.path inp.code with
        | .ok () => return { ok := true, error := none }
        | .error err =>
          rt.upsertCodeResult {
            tabId := inp.tabId
            blockId := inp.blockId
            action := .write
            ok := false
            exitCode := 1
            timedOut := false
            cancelled := false
            output := err
            lang := ""
            path := inp.path
            formattedReply := none
          }
          rt.bumpVersion
          return { ok := false, error := some err }

    | "/api/tabs/run-turn-commands" =>
      postJson req runTurnCommandsInNamed runTurnCommandsOutNamed fun inp => do
        match ← dispatchTurnManualCommands rt inp.tabId inp.turnId inp.selectedBlocks with
        | .ok () => return { ok := true, error := none }
        | .error err => return { ok := false, error := some err }

    | "/api/tabs/edit-turn" =>
      postJson req editTurnInNamed editTurnOutNamed fun inp => do
        let ok ← editTabTurn rt inp.tabId inp.turnId inp.chatContent
        return { ok := ok }

    | "/api/tabs/select-variant" =>
      postJson req selectVariantInNamed selectVariantOutNamed fun inp => do
        let ok ← applyUserVariantChoice rt inp.tabId inp.variantIndex
        return { ok := ok }

    | "/api/tabs/submit-prompt" =>
      postJson req submitPromptInNamed submitPromptOutNamed fun inp => do
        let some _ ← rt.getTab? inp.tabId | return { ok := false, error := some "Tab not found" }
        if inp.text.isEmpty then return { ok := false, error := some "Prompt text is empty" }
        if ← rt.sendSubmitPrompt inp.tabId inp.text then
          discard <| rt.modifyTab inp.tabId fun cur => { cur with lastCommandFailed := false }
          cancelPromptQueueTimer rt inp.tabId
          rt.addLog s!"Submitted prompt from Web UI to [{inp.tabId}]" .info
          return { ok := true, error := none }
        else
          return { ok := false, error := some "Extension socket not connected" }

    | "/api/tabs/export" =>
      postJson req exportTabInNamed exportTabOutNamed fun inp => do
        let some _ ← rt.getTab? inp.tabId | return { ok := false }
        if ← rt.sendTriggerExport inp.tabId then
          rt.addLog s!"Requested export for [{inp.tabId}]" .info
          return { ok := true }
        return { ok := false }

    | "/api/tasks/cancel" =>
      postJson req cancelTaskInNamed cancelTaskOutNamed fun inp =>
        handleCancel rt inp

    | "/api/fs/list-dirs" =>
      postJson req listDirsInNamed listDirsOutNamed fun inp => do
        let cwd ← match ← rt.getTab? inp.tabId with
          | some t => pure t.cwd
          | none => do let s ← rt.settings.atomically get; pure s.cwd
        let dirs ← listDirectories cwd inp.partialPath
        return { tabId := inp.tabId, dirs := dirs }

    | "/api/fs/plan-extract" =>
      postJson req planExtractInNamed planExtractOutNamed fun inp => do
        let cwd ← match ← rt.getTab? inp.tabId with
          | some t => pure t.cwd
          | none => do let s ← rt.settings.atomically get; pure s.cwd
        let planned ← planWriteFiles cwd inp.items
        return { tabId := inp.tabId, items := planned }

    | "/api/fs/apply-extract" =>
      postJson req applyExtractInNamed applyExtractOutNamed fun inp => do
        let cwd ← match ← rt.getTab? inp.tabId with
          | some t => pure t.cwd
          | none => do let s ← rt.settings.atomically get; pure s.cwd
        let results ← applyWriteFiles cwd inp.items
        let okCount := results.foldl (fun acc r => if r.ok then acc + 1 else acc) 0
        rt.addLog s!"Extracted/wrote {okCount}/{results.size} file(s)"
          (if okCount == results.size then .success else .warn)
        return { results := results }

    | "/api/prompt-queue/enqueue" =>
      postJson req enqueuePromptInNamed enqueuePromptOutNamed fun inp => do
        let item? ← enqueuePrompt rt inp.tabId inp.text
        return { ok := item?.isSome }

    | "/api/prompt-queue/remove" =>
      postJson req removeQueuedPromptInNamed removeQueuedPromptOutNamed fun inp => do
        let ok ← removeQueuedPrompt rt inp.tabId inp.id
        return { ok := ok }

    | "/api/prompt-queue/update" =>
      postJson req updateQueuedPromptInNamed updateQueuedPromptOutNamed fun inp => do
        let ok ← updateQueuedPrompt rt inp.tabId inp.id inp.text
        return { ok := ok }

    | "/api/prompt-queue/clear" =>
      postJson req clearPromptQueueInNamed clearPromptQueueOutNamed fun inp => do
        let cnt ← clearPromptQueue rt inp.tabId
        return { ok := cnt > 0 }

    | "/api/prompt-queue/move" =>
      postJson req moveQueuedPromptInNamed moveQueuedPromptOutNamed fun inp => do
        let ok ← moveQueuedPrompt rt inp.tabId inp.id inp.direction
        return { ok := ok }

    | "/api/prompt-queue/send-now" =>
      postJson req sendQueuedPromptNowInNamed sendQueuedPromptNowOutNamed fun inp => do
        let ok ← sendQueuedPromptNow rt inp.tabId inp.id
        return { ok := ok }

    | "/api/config" =>
      postJson req setServerConfigInNamed setServerConfigOutNamed fun inp => do
        let curSettings ← rt.settings.atomically get
        let nextSettings ← patchAndSaveSettings rt.config curSettings {
          stopOnError := inp.stopOnError
          maxRpm := inp.maxRpm
          promptQueue := inp.promptQueue
          logRotation := inp.logRotation
        }
        rt.settings.atomically (set nextSettings)
        rt.stopOnError.set nextSettings.stopOnError
        rt.maxRpm.set nextSettings.maxRpm
        rt.addLog "Updated server configuration" .info
        let tabsList ← rt.tabs.atomically get
        for (tid, _) in tabsList do
          schedulePromptQueueDrain rt tid true
        rt.bumpVersion
        return { ok := true, serverConfig := nextSettings.toServerConfigDto }

    | _ =>
      return withCors Response.notFound

  if req.method == "GET" || req.method == "HEAD" then
    if req.path.startsWith "/api/" then
      return withCors Response.notFound
    return ← serveStatic rt.config req.path

  return withCors Response.notFound

end Server
