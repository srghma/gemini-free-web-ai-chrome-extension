module

public import TsJsonCodecExtra
public import ApiTypes.Frontend.GetState.Out
public import AiResponseParser.ValidMinutesDuration.JsonCodec

@[expose] public section

namespace ApiTypes.Frontend.SetServerConfig

open TsJsonCodecExtra
open ApiTypes.Frontend.GetState
open AiResponseParser

def validMinutesDurationTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

structure PromptQueueConfigPatch where
  autoSend : Option Bool := none
  onlyIfNoCommands : Option Bool := none
  combineAll : Option Bool := none
  delayMs : Option Nat := none
  pauseOnError : Option Bool := none
  deriving Repr, BEq, Inhabited

structure LogRotationConfigPatch where
  maxLines : Option Nat := none
  maxChars : Option Nat := none
  maxBackups : Option Nat := none
  deriving Repr, BEq, Inhabited

structure SetServerConfigIn where
  autoExecute : Option Bool := none
  batchFailurePolicy : Option BatchFailurePolicy := none
  maxRpm : Option Nat := none
  promptQueue : Option PromptQueueConfigPatch := none
  logRotation : Option LogRotationConfigPatch := none
  deepseekContinueDelayMs : Option Nat := none
  defaultTimeout : Option ValidMinutesDuration
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Frontend_SetServerConfig_In := "frontend/set_server_config/in.ts"

def promptQueueConfigPatchNamed : TsNamedCodec PromptQueueConfigPatch :=
  named relFile_ApiTypes_Frontend_SetServerConfig_In "PromptQueueConfigPatch" <|
    object "PromptQueueConfigPatch" <|
      PromptQueueConfigPatch.mk
        <$> (·.autoSend) ~: propOptional "autoSend" boolean
        <*> (·.onlyIfNoCommands) ~: propOptional "onlyIfNoCommands" boolean
        <*> (·.combineAll) ~: propOptional "combineAll" boolean
        <*> (·.delayMs) ~: propOptional "delayMs" nat
        <*> (·.pauseOnError) ~: propOptional "pauseOnError" boolean

def logRotationConfigPatchNamed : TsNamedCodec LogRotationConfigPatch :=
  named relFile_ApiTypes_Frontend_SetServerConfig_In "LogRotationConfigPatch" <|
    object "LogRotationConfigPatch" <|
      LogRotationConfigPatch.mk
        <$> (·.maxLines) ~: propOptional "maxLines" nat
        <*> (·.maxChars) ~: propOptional "maxChars" nat
        <*> (·.maxBackups) ~: propOptional "maxBackups" nat

def setServerConfigInNamed : TsNamedCodec SetServerConfigIn :=
  named relFile_ApiTypes_Frontend_SetServerConfig_In "SetServerConfigIn" <|
    object "SetServerConfigIn" <|
      SetServerConfigIn.mk
        <$> (·.autoExecute) ~: propOptional "autoExecute" boolean
        <*> (·.batchFailurePolicy) ~: propOptional "batchFailurePolicy" batchFailurePolicyNamed.codec
        <*> (·.maxRpm) ~: propOptional "maxRpm" nat
        <*> (·.promptQueue) ~: propOptional "promptQueue" promptQueueConfigPatchNamed.codec
        <*> (·.logRotation) ~: propOptional "logRotation" logRotationConfigPatchNamed.codec
        <*> (·.deepseekContinueDelayMs) ~: propOptional "deepseekContinueDelayMs" nat
        <*> (·.defaultTimeout) ~: propOptional "defaultTimeout" validMinutesDurationTsCodec

def inDecls : List TsDecl := [
  promptQueueConfigPatchNamed.decl,
  logRotationConfigPatchNamed.decl,
  setServerConfigInNamed.decl
]

end ApiTypes.Frontend.SetServerConfig
