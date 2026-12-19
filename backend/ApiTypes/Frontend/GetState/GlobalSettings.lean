module

public import TsJsonCodecExtra
public import AiResponseParser.ValidMinutesDuration.JsonCodec

@[expose] public section

namespace ApiTypes.Frontend.GetState

open TsJsonCodecExtra
open AiResponseParser

def globalSettingsValidMinutesTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

structure PromptQueueConfig where
  autoSend : Bool := true
  onlyIfNoCommands : Bool := true
  combineAll : Bool := false
  delayMs : Nat := 500
  pauseOnError : Bool := true
  deriving Repr, BEq, Inhabited

structure LogRotationConfig where
  maxLines : Nat := 1000000
  maxChars : Nat := 50000000
  maxBackups : Nat := 3
  deriving Repr, BEq, Inhabited

inductive BatchFailurePolicy where
  | continueAll
  | skipUnsafeScripts
  | stopAll
  deriving Repr, BEq, Inhabited

structure ServerConfigDto where
  autoExecute : Bool := true
  batchFailurePolicy : BatchFailurePolicy := .continueAll
  maxRpm : Nat := 15
  promptQueue : PromptQueueConfig := {}
  logRotation : LogRotationConfig := {}
  deepseekContinueDelayMs : Nat := 3000
  defaultTimeout : ValidMinutesDuration
  deriving Repr, BEq

def relFile_ApiTypes_Frontend_GlobalSettings := "frontend/settings/global.ts"

def promptQueueConfigNamed : TsNamedCodec PromptQueueConfig :=
  named relFile_ApiTypes_Frontend_GlobalSettings "PromptQueueConfig" <|
    object "PromptQueueConfig" <|
      PromptQueueConfig.mk
        <$> (·.autoSend) ~: prop "autoSend" boolean
        <*> (·.onlyIfNoCommands) ~: prop "onlyIfNoCommands" boolean
        <*> (·.combineAll) ~: prop "combineAll" boolean
        <*> (·.delayMs) ~: prop "delayMs" nat
        <*> (·.pauseOnError) ~: prop "pauseOnError" boolean

def logRotationConfigNamed : TsNamedCodec LogRotationConfig :=
  named relFile_ApiTypes_Frontend_GlobalSettings "LogRotationConfig" <|
    object "LogRotationConfig" <|
      LogRotationConfig.mk
        <$> (·.maxLines) ~: prop "maxLines" nat
        <*> (·.maxChars) ~: prop "maxChars" nat
        <*> (·.maxBackups) ~: prop "maxBackups" nat

def batchFailurePolicyNamed : TsNamedCodec BatchFailurePolicy :=
  named relFile_ApiTypes_Frontend_GlobalSettings "BatchFailurePolicy" <|
    tsEnumCodec BatchFailurePolicy
      | .continueAll => "continueAll"
      | .skipUnsafeScripts => "skipUnsafeScripts"
      | .stopAll => "stopAll"

def serverConfigDtoNamed : TsNamedCodec ServerConfigDto :=
  named relFile_ApiTypes_Frontend_GlobalSettings "ServerConfigDto" <|
    object "ServerConfigDto" <|
      ServerConfigDto.mk
        <$> (·.autoExecute) ~: prop "autoExecute" boolean
        <*> (·.batchFailurePolicy) ~: prop "batchFailurePolicy" batchFailurePolicyNamed.codec
        <*> (·.maxRpm) ~: prop "maxRpm" nat
        <*> (·.promptQueue) ~: prop "promptQueue" promptQueueConfigNamed.codec
        <*> (·.logRotation) ~: prop "logRotation" logRotationConfigNamed.codec
        <*> (·.deepseekContinueDelayMs) ~: prop "deepseekContinueDelayMs" nat
        <*> (·.defaultTimeout) ~: prop "defaultTimeout" globalSettingsValidMinutesTsCodec

def globalSettingsOutDecls : List TsDecl := [
  promptQueueConfigNamed.decl,
  logRotationConfigNamed.decl,
  batchFailurePolicyNamed.decl,
  serverConfigDtoNamed.decl
]

end ApiTypes.Frontend.GetState
