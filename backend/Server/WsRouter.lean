import Lean.Data.Json
import LeanTea.Net.WebSocketServer
import ApiTypes.Extension.Envelope.In
import ApiTypes.Frontend.Envelope.In
import ApiTypes.Frontend.Envelope.Out
import Server.State
import Server.Logger
import Server.TabDispatch
import Server.PromptQueue
import Server.FsOps

namespace Server

open Lean
open LeanTea.Net.WebSocketServer
open ApiTypes.Extension.Envelope
open ApiTypes.Extension.TabConnected
open ApiTypes.Extension.TabChatUpdate
open ApiTypes.Extension.TabDisconnected
open ApiTypes.Extension.ExportChatJson
open ApiTypes.Frontend.Envelope
open ApiTypes.Frontend.GetState

private def handleExtensionFrame (rt : RuntimeState) (conn : Conn)
    (boundTabId : IO.Ref (Option String)) (rawText : String) : IO Unit := do
  let curTabId := (← boundTabId.get).getD "unknown"
  let rot ← rt.getLogRotation
  rt.logger.logRawWs "RECV" curTabId rawText rot

  let json ← match Json.parse rawText with
    | .ok j => pure j
    | .error err =>
      rt.addLog s!"Ignored invalid JSON WS frame: {err}" .warn
      return

  let msg ← match extensionWsInNamed.codec.codec.decode json with
    | .ok m => pure m
    | .error err =>
      rt.addLog s!"Ignored unrecognized WS frame: {err}" .warn
      return

  match msg with
  | .tabConnected payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then return
    boundTabId.set (some tabId)
    rt.extSockets.atomically (modify (fun xs => (tabId, conn) :: xs.filter (·.1 != tabId)))
    let (_, isNew) ← rt.getOrCreateTabWithFlag tabId
    let ts ← nowIsoSec
    let updated? ← rt.modifyTab tabId fun cur =>
      let curMerged := mergeTabTurns cur payload.turns
      let handled := curMerged.turns.toList.map (·.id)
      { curMerged with
        provider := payload.provider <|> cur.provider
        title := payload.title
        promptText := payload.promptText
        buttonLabel := payload.buttonLabel
        lastSeen := ts
        handledTurnIds := handled }
    handlePreferenceVote rt tabId payload.preferenceVote
    let turnCount := (updated?.map (·.turns.size)).getD 0
    let title := (updated?.map (·.title)).getD payload.title
    if isNew then
      rt.broadcastChatCreated tabId
    else
      rt.broadcastChatUpdated tabId
    rt.addLog s!"Chrome tab connected: [{tabId}] ({title}) - {turnCount} turns" .success

  | .tabChatUpdate payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then return
    boundTabId.set (some tabId)
    rt.extSockets.atomically (modify (fun xs => (tabId, conn) :: xs.filter (·.1 != tabId)))
    let (_, isNew) ← rt.getOrCreateTabWithFlag tabId
    let ts ← nowIsoSec
    discard <| rt.modifyTab tabId fun cur =>
      let cur' := match payload.turns with
        | some tsArr => mergeTabTurns cur tsArr
        | none => cur
      { cur' with
        provider := payload.provider <|> cur.provider
        title := payload.title.getD cur.title
        isPrinting := payload.isPrinting.getD cur.isPrinting
        buttonLabel := payload.buttonLabel.getD cur.buttonLabel
        promptText := payload.promptText.getD cur.promptText
        lastSeen := ts }
    match payload.preferenceVote with
    | none => pure ()
    | some vote? => handlePreferenceVote rt tabId vote?
    if isNew then
      rt.broadcastChatCreated tabId
    else
      rt.broadcastChatUpdated tabId
    checkAndDispatchSettledTurns rt tabId
    schedulePromptQueueDrain rt tabId
    rt.bumpVersion

  | .exportChatJson payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then return
    let expDir : System.FilePath := ⟨rt.config.exportsDir⟩
    IO.FS.createDirAll expDir
    let ts ← nowIsoCompact
    let fileName := s!"{tabId}_{ts}.json"
    let outPath := expDir / fileName
    IO.FS.writeFile outPath (payload.exportJson.pretty)
    rt.addLog s!"Saved chat JSON export for [{tabId}] -> {fileName}" .success

  | .tabDisconnected payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then return
    cancelPromptQueueTimer rt tabId
    rt.tabs.atomically (modify (·.filter (·.1 != tabId)))
    rt.extSockets.atomically (modify (·.filter (·.1 != tabId)))
    rt.broadcastChatRemoved tabId
    rt.addLog s!"Tab disconnected: [{tabId}]" .info

private def handleUiFrame (rt : RuntimeState) (conn : Conn) (rawText : String) : IO Unit := do
  let json ← match Json.parse rawText with
    | .ok j => pure j
    | .error err =>
      rt.addLog s!"Ignored invalid UI JSON WS frame: {err}" .warn
      return

  let msg ← match frontendWsInNamed.codec.codec.decode json with
    | .ok m => pure m
    | .error err =>
      rt.addLog s!"Ignored unrecognized UI WS frame: {err}" .warn
      return

  match msg with
  | .setCwd inp =>
    let some t ← rt.getTab? inp.tabId
      | discard <| RuntimeState.sendUiConn conn (.cwdResult { ok := false, tabId := inp.tabId, cwd := "", error := "Tab not found" })
        return
    let target := inp.cwd.trimAscii.copy
    match ← Common.execCd ⟨t.cwd⟩ target with
    | .ok resolved =>
      let nextCwd := resolved.toString
      discard <| rt.modifyTab inp.tabId fun cur => { cur with cwd := nextCwd }
      let curSettings ← rt.settings.atomically get
      let nextSettings ← patchAndSaveSettings rt.config curSettings { cwd := some nextCwd }
      rt.settings.atomically (set nextSettings)
      discard <| RuntimeState.sendUiConn conn (.cwdResult { ok := true, tabId := inp.tabId, cwd := nextCwd, error := "" })
      rt.broadcastChatUpdated inp.tabId
      rt.addLog s!"[{inp.tabId}] pwd -> {nextCwd}" .info
    | .error errMsg =>
      discard <| RuntimeState.sendUiConn conn (.cwdResult { ok := false, tabId := inp.tabId, cwd := t.cwd, error := errMsg })
      rt.addLog s!"[{inp.tabId}] cd failed: {errMsg}" .error

  | .setAutoExecute inp =>
    let some _ ← rt.getTab? inp.tabId | return
    discard <| rt.modifyTab inp.tabId fun cur => { cur with autoExecute := inp.autoExecute }
    let curSettings ← rt.settings.atomically get
    let nextSettings ← patchAndSaveSettings rt.config curSettings { autoExecute := some inp.autoExecute }
    rt.settings.atomically (set nextSettings)
    rt.addLog s!"[{inp.tabId}] Auto-execute {if inp.autoExecute then "enabled" else "paused"}" .info
    if inp.autoExecute then
      checkAndDispatchSettledTurns rt inp.tabId
    rt.broadcastChatUpdated inp.tabId
    rt.bumpVersion

  | .executeBlock inp =>
    let some _ ← rt.getTab? inp.tabId | return
    match ← dispatchCodeBlockExecution rt inp.tabId inp.blockId inp.lang inp.code inp.autoSubmit with
    | .ok () => pure ()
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

  | .writeBlock inp =>
    let some _ ← rt.getTab? inp.tabId | return
    match ← dispatchCodeBlockWrite rt inp.tabId inp.blockId inp.path inp.code with
    | .ok () => pure ()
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

  | .runTurnCommands inp =>
    discard <| dispatchTurnManualCommands rt inp.tabId inp.turnId inp.selectedBlocks

  | .editTurn inp =>
    discard <| editTabTurn rt inp.tabId inp.turnId inp.chatContent

  | .selectVariant inp =>
    discard <| applyUserVariantChoice rt inp.tabId inp.variantIndex

  | .submitPrompt inp =>
    let some _ ← rt.getTab? inp.tabId | return
    if inp.text.isEmpty then return
    if ← rt.sendSubmitPrompt inp.tabId inp.text then
      discard <| rt.modifyTab inp.tabId fun cur => { cur with lastCommandFailed := false }
      cancelPromptQueueTimer rt inp.tabId
      rt.broadcastChatUpdated inp.tabId
      rt.addLog s!"Submitted prompt from Web UI to [{inp.tabId}]" .info
    else
      rt.addLog s!"Failed submitting prompt to [{inp.tabId}]: extension socket not connected" .warn

  | .exportTab inp =>
    let some _ ← rt.getTab? inp.tabId | return
    if ← rt.sendTriggerExport inp.tabId then
      rt.addLog s!"Requested export for [{inp.tabId}]" .info

  | .cancelTask inp =>
    discard <| cancelTask rt inp

  | .listDirs inp =>
    let cwd ← match ← rt.getTab? inp.tabId with
      | some t => pure t.cwd
      | none => do let s ← rt.settings.atomically get; pure s.cwd
    let dirs ← listDirectories cwd inp.partialPath
    discard <| RuntimeState.sendUiConn conn (.dirsResult { tabId := inp.tabId, dirs })

  | .planExtract inp =>
    let some t ← rt.getTab? inp.tabId
      | discard <| RuntimeState.sendUiConn conn (.extractPlan { tabId := inp.tabId, items := #[] })
        return
    let items := match t.turns.find? (·.id == inp.turnId) with
      | some turn => extractTurnFilesForPlan turn
      | none => #[]
    let planned ← planWriteFiles t.cwd items
    discard <| RuntimeState.sendUiConn conn (.extractPlan { tabId := inp.tabId, items := planned })

  | .applyExtract inp =>
    let some t ← rt.getTab? inp.tabId
      | discard <| RuntimeState.sendUiConn conn (.extractApplied { results := #[] })
        return
    let results ← applyWriteFiles t.cwd inp.items
    let okCount := results.foldl (fun acc r => if r.ok then acc + 1 else acc) 0
    rt.addLog s!"[{inp.tabId}] Extracted {okCount}/{results.size} file(s) to {t.cwd}" .success
    discard <| RuntimeState.sendUiConn conn (.extractApplied { results })

  | .enqueuePrompt inp =>
    if let some _ ← enqueuePrompt rt inp.tabId inp.text then
      rt.broadcastChatUpdated inp.tabId

  | .removeQueuedPrompt inp =>
    if ← removeQueuedPrompt rt inp.tabId inp.id then
      rt.broadcastChatUpdated inp.tabId

  | .updateQueuedPrompt inp =>
    if ← updateQueuedPrompt rt inp.tabId inp.id inp.text then
      rt.broadcastChatUpdated inp.tabId

  | .clearPromptQueue inp =>
    if (← clearPromptQueue rt inp.tabId) > 0 then
      rt.broadcastChatUpdated inp.tabId

  | .moveQueuedPrompt inp =>
    if ← moveQueuedPrompt rt inp.tabId inp.id inp.direction then
      rt.broadcastChatUpdated inp.tabId

  | .sendQueuedPromptNow inp =>
    if ← sendQueuedPromptNow rt inp.tabId inp.id then
      rt.broadcastChatUpdated inp.tabId

  | .setServerConfig inp =>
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
    rt.broadcastSettingsUpdated
    rt.addLog "Updated server configuration" .info
    let tabsList ← rt.tabs.atomically get
    for (tid, _) in tabsList do
      schedulePromptQueueDrain rt tid true
    rt.bumpVersion

def wsRouter (rt : RuntimeState) : Router := fun req => do
  if req.path == "/ws" then
    return some (.ok fun conn => do
      let boundTabId ← IO.mkRef (none : Option String)
      try
        while true do
          match ← conn.recv with
          | some (.text rawText) =>
            handleExtensionFrame rt conn boundTabId rawText
          | some (.binary _) =>
            pure ()
          | none =>
            break
      finally
        if let some tabId ← boundTabId.get then
          rt.extSockets.atomically (modify (·.filter (·.1 != tabId))))

  if req.path == "/ui" then
    return some (.ok fun conn => do
      let connId ← rt.nextUiConnId.atomically do
        let n ← get
        set (n + 1)
        return n
      rt.uiSockets.atomically (modify ((connId, conn) :: ·))
      try
        let snap ← rt.toGetStateOut
        discard <| RuntimeState.sendUiConn conn (.chatsStateSnapshot snap)
        while true do
          match ← conn.recv with
          | some (.text rawText) =>
            handleUiFrame rt conn rawText
          | some (.binary _) =>
            pure ()
          | none =>
            break
      finally
        rt.uiSockets.atomically (modify (·.filter (·.1 != connId))))

  return none

end Server
