module

public import Lean.Data.Json
public import LeanTea.Net.WebSocketServer
public import ApiTypes.Extension.Envelope.In
public import ApiTypes.Frontend.Envelope.In
public import ApiTypes.Frontend.Envelope.Out
public import Server.State
public import Server.Logger
public import Server.TabDispatch
public import Server.PromptQueue
public import Server.FsOps

@[expose] public section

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

def disconnectTab (rt : RuntimeState) (tabId : String) : IO Unit := do
  cancelPromptQueueTimer rt tabId
  let removed ← rt.tabs.atomically do
    let list ← get
    let hasTab := list.any (·.1 == tabId)
    if hasTab then
      set (list.filter (·.1 != tabId))
    return hasTab
  rt.extSockets.atomically (modify (·.filter (·.1 != tabId)))
  if removed then
    rt.broadcastChatRemoved tabId
    rt.addLog s!"Tab disconnected: [{tabId}]" .info

def handleExtensionFrame (rt : RuntimeState) (conn : Conn)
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
    if tabId.isEmpty then
      rt.addLog "Rejected extension frame (tab_connected): empty tabId" .error
      return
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
    if tabId.isEmpty then
      rt.addLog "Rejected extension frame (tab_chat_update): empty tabId" .error
      return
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
    if tabId.isEmpty then
      rt.addLog "Rejected extension frame (export_chat_json): empty tabId" .error
      return
    let expDir : System.FilePath := ⟨rt.config.exportsDir⟩
    IO.FS.createDirAll expDir
    let ts ← nowIsoCompact
    let uniqueMs ← IO.monoMsNow
    let fileName := s!"{tabId}_{ts}-{uniqueMs}.json"
    let outPath := expDir / fileName
    try
      IO.FS.writeFile outPath (payload.exportJson.pretty)
      rt.addLog s!"Saved chat JSON export for [{tabId}] -> {fileName}" .success
      rt.broadcastUi (.exportTabResult { tabId, ok := true, filePath := some outPath.toString, error := none })
    catch e =>
      let errMsg := s!"{e}"
      rt.addLog s!"Failed saving chat JSON export for [{tabId}]: {errMsg}" .error
      rt.broadcastUi (.exportTabResult { tabId, ok := false, filePath := none, error := some errMsg })

  | .tabDisconnected payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then
      rt.addLog "Rejected extension frame (tab_disconnected): empty tabId" .error
      return
    disconnectTab rt tabId

def handleUiFrame (rt : RuntimeState) (conn : Conn) (rawText : String) : IO Unit := do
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
      discard <| RuntimeState.sendUiConn conn (.cwdResult { ok := true, tabId := inp.tabId, cwd := nextCwd, error := "" })
      rt.broadcastChatUpdated inp.tabId
      rt.addLog s!"[{inp.tabId}] pwd -> {nextCwd}" .info
    | .error errMsg =>
      discard <| RuntimeState.sendUiConn conn (.cwdResult { ok := false, tabId := inp.tabId, cwd := t.cwd, error := errMsg })
      rt.addLog s!"[{inp.tabId}] cd failed: {errMsg}" .error

  | .setAutoExecute inp =>
    let some _ ← rt.getTab? inp.tabId
      | rt.addLog s!"setAutoExecute failed: tab not found ({inp.tabId})" .error
        return
    discard <| rt.modifyTab inp.tabId fun cur =>
      { cur with
        autoExecute := inp.autoExecute
        loopAutodetectionPrevRunData := if inp.autoExecute then .prevRunHadOnlyErrorsOrWasEmpty else cur.loopAutodetectionPrevRunData
        loopAutodetectionPrevRunTurnId := if inp.autoExecute then none else cur.loopAutodetectionPrevRunTurnId }
    rt.addLog s!"[{inp.tabId}] Auto-execute {if inp.autoExecute then "enabled" else "paused"}" .info
    if inp.autoExecute then
      checkAndDispatchSettledTurns rt inp.tabId
    rt.broadcastChatUpdated inp.tabId
    rt.bumpVersion

  | .executeBlock inp =>
    match ← dispatchCodeBlockExecution rt inp.tabId inp.turnId inp.blockId inp.autoSubmit with
    | .ok () => pure ()
    | .error err =>
      rt.addLog s!"executeBlock failed [{inp.tabId}]: {err}" .error
      rt.upsertCodeResult {
        tabId := inp.tabId
        blockId := inp.blockId
        action := .execute
        ok := false
        exitCode := 1
        timedOut := false
        cancelled := false
        output := err
        lang := ""
        path := ""
        formattedReply := none
      }
      rt.bumpVersion

  | .writeBlock inp =>
    match ← dispatchCodeBlockWrite rt inp.tabId inp.blockId inp.path inp.code with
    | .ok () => pure ()
    | .error err =>
      rt.addLog s!"writeBlock failed [{inp.tabId}]: {err}" .error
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
    match ← dispatchTurnManualCommands rt inp.tabId inp.turnId inp.selectedBlocks with
    | .ok () => pure ()
    | .error err => rt.addLog s!"runTurnCommands failed [{inp.tabId}]: {err}" .error

  | .editTurn inp =>
    if !(← editTabTurn rt inp.tabId inp.turnId inp.chatContent) then
      rt.addLog s!"editTurn failed [{inp.tabId}]: turn {inp.turnId} not found" .error

  | .selectVariant inp =>
    if !(← applyUserVariantChoice rt inp.tabId inp.variantIndex) then
      rt.addLog s!"selectVariant failed [{inp.tabId}]: variant {inp.variantIndex} failed" .error

  | .submitPrompt inp =>
    let some _ ← rt.getTab? inp.tabId
      | rt.addLog s!"submitPrompt failed: tab not found ({inp.tabId})" .error
        return
    if inp.text.isEmpty then
      rt.addLog s!"submitPrompt failed [{inp.tabId}]: empty prompt text" .error
      return
    match ← tryConsumeRateLimit rt inp.tabId with
    | .error waitMs =>
      let maxRpm ← rt.maxRpm.get
      rt.addLog s!"[{inp.tabId}] Rate limited ({maxRpm} RPM); wait {waitMs}ms before submitting" .warn
      return
    | .ok () => pure ()
    if ← rt.sendSubmitPrompt inp.tabId inp.text then
      discard <| rt.modifyTab inp.tabId fun cur => { cur with lastCommandFailed := false }
      cancelPromptQueueTimer rt inp.tabId
      rt.broadcastChatUpdated inp.tabId
      rt.addLog s!"Submitted prompt from Web UI to [{inp.tabId}]" .info
    else
      rt.addLog s!"Failed submitting prompt to [{inp.tabId}]: extension socket not connected" .warn

  | .exportTab inp =>
    let some _ ← rt.getTab? inp.tabId
      | discard <| RuntimeState.sendUiConn conn
          (.exportTabResult { tabId := inp.tabId, ok := false, filePath := none, error := some s!"Tab not found ({inp.tabId})" })
        rt.addLog s!"exportTab failed: tab not found ({inp.tabId})" .error
        return
    if ← rt.sendTriggerExport inp.tabId then
      rt.addLog s!"Requested export for [{inp.tabId}]" .info
    else
      discard <| RuntimeState.sendUiConn conn
        (.exportTabResult { tabId := inp.tabId, ok := false, filePath := none, error := some "Extension socket not connected" })
      rt.addLog s!"exportTab failed [{inp.tabId}]: extension socket not connected" .error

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
      | rt.addLog s!"planExtract failed: tab not found ({inp.tabId})" .error
        discard <| RuntimeState.sendUiConn conn (.extractPlan { tabId := inp.tabId, items := #[] })
        return
    let items ← match t.turns.find? (·.id == inp.turnId) with
      | some turn => do
        let timeout ← rt.effectiveTimeout t
        pure (extractTurnFilesForPlan timeout turn)
      | none =>
        rt.addLog s!"planExtract failed [{inp.tabId}]: turn {inp.turnId} not found" .error
        pure #[]
    let planned ← planWriteFiles t.cwd items
    discard <| RuntimeState.sendUiConn conn (.extractPlan { tabId := inp.tabId, items := planned })

  | .applyExtract inp =>
    let some t ← rt.getTab? inp.tabId
      | rt.addLog s!"applyExtract failed: tab not found ({inp.tabId})" .error
        discard <| RuntimeState.sendUiConn conn (.extractApplied { results := #[] })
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
      autoExecute := inp.autoExecute
      batchFailurePolicy := inp.batchFailurePolicy
      maxRpm := inp.maxRpm
      promptQueue := inp.promptQueue
      logRotation := inp.logRotation
      defaultTimeout := inp.defaultTimeout
    }
    rt.settings.atomically (set nextSettings)
    rt.batchFailurePolicy.set nextSettings.batchFailurePolicy
    rt.maxRpm.set nextSettings.maxRpm
    rt.broadcastSettingsUpdated
    rt.addLog "Updated server configuration" .info
    let tabsList ← rt.tabs.atomically get
    for (tid, _) in tabsList do
      schedulePromptQueueDrain rt tid true
    rt.bumpVersion

  | .setChatTimeout inp =>
    let some _ ← rt.getTab? inp.tabId
      | rt.addLog s!"setChatTimeout failed: tab not found ({inp.tabId})" .error
        return
    let override :=
      if inp.inheritServerDefault then none
      else some inp.timeout
    discard <| rt.modifyTab inp.tabId fun cur =>
      { cur with timeoutOverride := override }
    let shown := match override with
      | some duration => toString duration
      | none => "server default"
    rt.addLog s!"[{inp.tabId}] timeout set to {shown}" .info
    rt.broadcastChatUpdated inp.tabId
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
          disconnectTab rt tabId)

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
