module

public import Lean.Data.Json
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.SetServerConfig.In
public import Server.Config
public import AiResponseParser.ValidMinutesDuration

@[expose] public section

namespace Server

open Lean
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.SetServerConfig
open AiResponseParser

structure PersistedDefaultSettings where
  autoExecute : Bool := true
  cwd : String
  batchFailurePolicy : BatchFailurePolicy := .continueAll
  maxRpm : Nat := 15
  promptQueue : PromptQueueConfig := {}
  logRotation : LogRotationConfig := {}
  deepseekContinueDelayMs : Nat := 3000
  defaultTimeout : ValidMinutesDuration
  deriving Repr, BEq

structure PersistedDefaultSettingsPatch where
  autoExecute : Option Bool := none
  cwd : Option String := none
  batchFailurePolicy : Option BatchFailurePolicy := none
  maxRpm : Option Nat := none
  promptQueue : Option PromptQueueConfigPatch := none
  logRotation : Option LogRotationConfigPatch := none
  deepseekContinueDelayMs : Option Nat := none
  defaultTimeout : Option ValidMinutesDuration
  deriving Repr, BEq, Inhabited

def defaultSettings (fallbackCwd : String) (defaultTimeout : ValidMinutesDuration)
    (batchFailurePolicy : BatchFailurePolicy := .continueAll) (maxRpm : Nat := 15) :
    PersistedDefaultSettings :=
  { autoExecute := true
    cwd := fallbackCwd
    batchFailurePolicy := batchFailurePolicy
    maxRpm := maxRpm
    promptQueue := {}
    logRotation := {}
    deepseekContinueDelayMs := 3000
    defaultTimeout := defaultTimeout }

def PersistedDefaultSettings.toServerConfigDto (s : PersistedDefaultSettings) : ServerConfigDto :=
  { autoExecute := s.autoExecute
    batchFailurePolicy := s.batchFailurePolicy
    maxRpm := s.maxRpm
    promptQueue := s.promptQueue
    logRotation := s.logRotation
    deepseekContinueDelayMs := s.deepseekContinueDelayMs
    defaultTimeout := s.defaultTimeout }

def normalizePromptQueuePatch (patch? : Option PromptQueueConfigPatch)
    (fallback : PromptQueueConfig) : PromptQueueConfig :=
  match patch? with
  | none => fallback
  | some p =>
    { autoSend := p.autoSend.getD fallback.autoSend
      onlyIfNoCommands := p.onlyIfNoCommands.getD fallback.onlyIfNoCommands
      combineAll := p.combineAll.getD fallback.combineAll
      delayMs := p.delayMs.getD fallback.delayMs
      pauseOnError := p.pauseOnError.getD fallback.pauseOnError }

def normalizeLogRotationPatch (patch? : Option LogRotationConfigPatch)
    (fallback : LogRotationConfig) : LogRotationConfig :=
  match patch? with
  | none => fallback
  | some p =>
    { maxLines := (p.maxLines.map (max 1)).getD fallback.maxLines
      maxChars := (p.maxChars.map (max 1)).getD fallback.maxChars
      maxBackups := p.maxBackups.getD fallback.maxBackups }

def applySettingsPatch (current : PersistedDefaultSettings) (patch : PersistedDefaultSettingsPatch)
    (dirExists : String → IO Bool) : IO PersistedDefaultSettings := do
  let nextCwd ← match patch.cwd with
    | some c =>
      let t := c.trimAscii.copy
      if !t.isEmpty && (← dirExists t) then pure t else pure current.cwd
    | none => pure current.cwd
  return {
    autoExecute := patch.autoExecute.getD current.autoExecute
    cwd := nextCwd
    batchFailurePolicy := patch.batchFailurePolicy.getD current.batchFailurePolicy
    maxRpm := (patch.maxRpm.getD current.maxRpm) |> fun r => if r == 0 then 0 else min 30 r
    promptQueue := normalizePromptQueuePatch patch.promptQueue current.promptQueue
    logRotation := normalizeLogRotationPatch patch.logRotation current.logRotation
    deepseekContinueDelayMs := min 120000 (patch.deepseekContinueDelayMs.getD current.deepseekContinueDelayMs)
    defaultTimeout := patch.defaultTimeout.getD current.defaultTimeout
  }

def getOptBool (j : Json) (k : String) : Option Bool :=
  (j.getObjValAs? Bool k).toOption

def getOptNat (j : Json) (k : String) : Option Nat :=
  (j.getObjValAs? Nat k).toOption

def getOptString (j : Json) (k : String) : Option String :=
  (j.getObjValAs? String k).toOption

def decodeTimeoutValue (j : Json) : Option ValidMinutesDuration :=
  match j with
  | .num n =>
    if n.exponent == 0 && n.mantissa > 0 then
      ValidMinutesDuration.ofMinutes? n.mantissa.toNat
    else none
  | .str raw => ValidMinutesDuration.parse? raw
  | _ => none

def decodeSettings (j : Json) (fallbackCwd : String) (dirExists : String → IO Bool)
    (defaultBatchFailurePolicy : BatchFailurePolicy := .continueAll) (defaultMaxRpm : Nat := 15) : IO PersistedDefaultSettings := do
  let timeout := (j.getObjVal? "defaultTimeout").toOption.bind decodeTimeoutValue <|>
    (getOptNat j "defaultTimeoutMinutes").bind ValidMinutesDuration.ofMinutes?
  let some timeout := timeout | throw <| IO.userError "settings.json must contain a valid defaultTimeout in whole minutes (1 to 1440)"
  let defaults := defaultSettings fallbackCwd timeout defaultBatchFailurePolicy defaultMaxRpm
  let pqPatch? : Option PromptQueueConfigPatch :=
    match j.getObjVal? "promptQueue" with
    | .ok pqJson => some {
        autoSend := getOptBool pqJson "autoSend"
        onlyIfNoCommands := getOptBool pqJson "onlyIfNoCommands"
        combineAll := getOptBool pqJson "combineAll"
        delayMs := getOptNat pqJson "delayMs"
        pauseOnError := getOptBool pqJson "pauseOnError"
      }
    | .error _ => none
  let lrPatch? : Option LogRotationConfigPatch :=
    match j.getObjVal? "logRotation" with
    | .ok lrJson => some {
        maxLines := getOptNat lrJson "maxLines"
        maxChars := getOptNat lrJson "maxChars"
        maxBackups := getOptNat lrJson "maxBackups"
      }
    | .error _ => none
  applySettingsPatch defaults {
    autoExecute := getOptBool j "autoExecute"
    cwd := getOptString j "cwd"
    batchFailurePolicy :=
      (match j.getObjValAs? String "batchFailurePolicy" with
       | .ok "skipUnsafeScripts" => some .skipUnsafeScripts
       | .ok "stopAll" => some .stopAll
       | .ok "continueAll" => some .continueAll
       | _ => none) <|>
      ((getOptBool j "stopOnError").map fun stop => if stop then .stopAll else .continueAll)
    maxRpm := getOptNat j "maxRpm"
    promptQueue := pqPatch?
    logRotation := lrPatch?
    deepseekContinueDelayMs := getOptNat j "deepseekContinueDelayMs"
    defaultTimeout := some timeout
  } dirExists

def encodeSettings (s : PersistedDefaultSettings) : Json :=
  Json.mkObj [
    ("autoExecute", Json.bool s.autoExecute),
    ("cwd", Json.str s.cwd),
    ("batchFailurePolicy", Json.str (match s.batchFailurePolicy with
      | .continueAll => "continueAll"
      | .skipUnsafeScripts => "skipUnsafeScripts"
      | .stopAll => "stopAll")),
    ("maxRpm", Json.num (s.maxRpm : Int)),
    ("promptQueue", Codec.encodeRaw promptQueueConfigNamed.codec.codec s.promptQueue),
    ("logRotation", Codec.encodeRaw logRotationConfigNamed.codec.codec s.logRotation),
    ("deepseekContinueDelayMs", Json.num (s.deepseekContinueDelayMs : Int)),
    ("defaultTimeout", Json.num ⟨Int.ofNat s.defaultTimeout.minutes, 0⟩)
  ]

def resolveSettingsPath (cfg : ServerConfig) : IO System.FilePath := do
  if let some p := cfg.settingsPath then
    return ⟨p⟩
  if let some envPath ← IO.getEnv "GEMINI_BRIDGE_SETTINGS_PATH" then
    if !envPath.trimAscii.isEmpty then
      return ⟨envPath⟩
  let configHome ← match ← IO.getEnv "XDG_CONFIG_HOME" with
    | some v => if !v.trimAscii.isEmpty then pure v else pure ((← IO.getEnv "HOME").getD "/tmp" ++ "/.config")
    | none => pure ((← IO.getEnv "HOME").getD "/tmp" ++ "/.config")
  return ⟨s!"{configHome}/gemini-bridge/settings.json"⟩

def checkDirExists (p : String) : IO Bool := do
  let fp : System.FilePath := ⟨p⟩
  if !(← fp.pathExists) then return false
  fp.isDir

def loadSettings (cfg : ServerConfig) : IO PersistedDefaultSettings := do
  let filePath ← resolveSettingsPath cfg
  if !(← filePath.pathExists) then
    throw <| IO.userError s!"Settings file does not exist: {filePath}; configure defaultTimeout in settings.json"
  let content ← IO.FS.readFile filePath
  match Json.parse content with
  | .ok j => decodeSettings j cfg.workspaceRoot checkDirExists
  | .error e => throw <| IO.userError s!"Failed to parse settings JSON from {filePath}: {e}"

def saveSettingsFile (cfg : ServerConfig) (settings : PersistedDefaultSettings) : IO Unit := do
  let filePath ← resolveSettingsPath cfg
  try
    if let some parent := filePath.parent then
      IO.FS.createDirAll parent
    IO.FS.writeFile filePath (encodeSettings settings |>.pretty)
  catch e =>
    IO.eprintln s!"[Settings] Failed to save settings to {filePath}: {e}"

def patchAndSaveSettings (cfg : ServerConfig) (current : PersistedDefaultSettings)
    (patch : PersistedDefaultSettingsPatch) : IO PersistedDefaultSettings := do
  let next ← applySettingsPatch current patch checkDirExists
  saveSettingsFile cfg next
  return next

end Server
