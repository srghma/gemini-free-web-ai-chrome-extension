import Lean.Data.Json
import LeanTea.Net.WebSocketServer
import ApiTypes.Extension.Envelope.In
import Server.State
import Server.Logger
import Server.TabDispatch
import Server.PromptQueue

namespace Server

open Lean
open LeanTea.Net.WebSocketServer
open ApiTypes.Extension.Envelope
open ApiTypes.Extension.TabConnected
open ApiTypes.Extension.TabChatUpdate
open ApiTypes.Extension.TabDisconnected
open ApiTypes.Extension.ExportChatJson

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
    let _ ← rt.getOrCreateTab tabId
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
    rt.addLog s!"Chrome tab connected: [{tabId}] ({title}) - {turnCount} turns" .success

  | .tabChatUpdate payload =>
    let tabId := payload.tabId
    if tabId.isEmpty then return
    boundTabId.set (some tabId)
    rt.extSockets.atomically (modify (fun xs => (tabId, conn) :: xs.filter (·.1 != tabId)))
    let _ ← rt.getOrCreateTab tabId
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
    | none => pure () -- Absent in payload: preserve existing vote
    | some vote? => handlePreferenceVote rt tabId vote?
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
    rt.addLog s!"Tab disconnected: [{tabId}]" .info

def wsRouter (rt : RuntimeState) : Router := fun req => do
  if req.path != "/ws" then
    return none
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
        rt.extSockets.atomically (modify (·.filter (·.1 != tabId)))
        -- Keep tab state if reconnect happens shortly, or log socket close
        pure ())

end Server
