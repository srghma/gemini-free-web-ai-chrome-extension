module

public import TsJsonCodecExtra
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types
public import AiResponseParser.ValidMinutesDuration.JsonCodec

@[expose] public section

namespace ApiTypes.Frontend.GetState

open TsJsonCodecExtra
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open AiResponseParser

def validMinutesDurationTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

structure QueuedPromptItem where
  id : String
  text : String
  createdAt : String
  deriving Repr, BEq, Inhabited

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
  batchFailurePolicy : BatchFailurePolicy := .continueAll
  maxRpm : Nat := 15
  promptQueue : PromptQueueConfig := {}
  logRotation : LogRotationConfig := {}
  /-- Delay before auto-clicking the DeepSeek "Continue" button after a
  transient server error ("Servidor no disponible temporalmente"). -/
  deepseekContinueDelayMs : Nat := 3000
  defaultTimeout : ValidMinutesDuration
  deriving Repr, BEq

inductive LogLevel where
  | info
  | success
  | warn
  | error
  deriving Repr, BEq, Inhabited

structure LogEntryDto where
  ts : String
  level : LogLevel
  message : String
  deriving Repr, BEq, Inhabited

structure ActiveTaskDto where
  taskId : Nat
  tabId : String
  lang : String
  timeout : Nat
  start : Nat
  idx : Nat
  total : Nat
  tail : Array String
  deriving Repr, BEq, Inhabited

inductive CodeBlockAction where
  | execute
  | write
  deriving Repr, BEq, Inhabited

structure CodeBlockResultDto where
  tabId : String
  blockId : String
  action : CodeBlockAction
  ok : Bool
  exitCode : Nat
  timedOut : Bool
  cancelled : Bool
  output : String
  lang : String
  path : String
  formattedReply : Option String := none
  deriving Repr, BEq, Inhabited

structure TabSessionDto where
  tabId : String
  createdAt : Nat := 0
  provider : Option String := none
  title : String
  isPrinting : Bool
  buttonLabel : String
  promptText : String
  cwd : String
  autoExecute : Bool
  lastSeen : String
  turns : Array ExtractedTurn
  parsedTurns : Array ParsedTurnDto := #[]
  pendingVariantChoice : Option PreferenceVoteData := none
  tasksCompleted : Nat
  tasksFailed : Nat
  queueDepth : Nat
  promptQueue : Array QueuedPromptItem
  timeoutOverride : Option ValidMinutesDuration
  deriving Repr, BEq, Inhabited

structure GetStateOut where
  version : Nat
  tasksCompleted : Nat
  tasksFailed : Nat
  queueDepth : Nat
  currentTask : Option ActiveTaskDto := none
  homeDir : Option String := none
  serverConfig : ServerConfigDto
  tabs : Array TabSessionDto
  logs : Array LogEntryDto
  codeResults : Array CodeBlockResultDto
  runningBlockIds : Array String
  deriving Repr, BEq

def relFile_ApiTypes_Frontend_GetState_Out := "frontend/get_state/out.ts"

def queuedPromptItemNamed : TsNamedCodec QueuedPromptItem :=
  named relFile_ApiTypes_Frontend_GetState_Out "QueuedPromptItem" <|
    object "QueuedPromptItem" <|
      QueuedPromptItem.mk
        <$> (·.id) ~: prop "id" string
        <*> (·.text) ~: prop "text" string
        <*> (·.createdAt) ~: prop "createdAt" string

def promptQueueConfigNamed : TsNamedCodec PromptQueueConfig :=
  named relFile_ApiTypes_Frontend_GetState_Out "PromptQueueConfig" <|
    object "PromptQueueConfig" <|
      PromptQueueConfig.mk
        <$> (·.autoSend) ~: prop "autoSend" boolean
        <*> (·.onlyIfNoCommands) ~: prop "onlyIfNoCommands" boolean
        <*> (·.combineAll) ~: prop "combineAll" boolean
        <*> (·.delayMs) ~: prop "delayMs" nat
        <*> (·.pauseOnError) ~: prop "pauseOnError" boolean

def logRotationConfigNamed : TsNamedCodec LogRotationConfig :=
  named relFile_ApiTypes_Frontend_GetState_Out "LogRotationConfig" <|
    object "LogRotationConfig" <|
      LogRotationConfig.mk
        <$> (·.maxLines) ~: prop "maxLines" nat
        <*> (·.maxChars) ~: prop "maxChars" nat
        <*> (·.maxBackups) ~: prop "maxBackups" nat

def batchFailurePolicyNamed : TsNamedCodec BatchFailurePolicy :=
  named relFile_ApiTypes_Frontend_GetState_Out "BatchFailurePolicy" <|
    tsEnumCodec BatchFailurePolicy
      | .continueAll => "continueAll"
      | .skipUnsafeScripts => "skipUnsafeScripts"
      | .stopAll => "stopAll"

def serverConfigDtoNamed : TsNamedCodec ServerConfigDto :=
  named relFile_ApiTypes_Frontend_GetState_Out "ServerConfigDto" <|
    object "ServerConfigDto" <|
      ServerConfigDto.mk
        <$> (·.batchFailurePolicy) ~: prop "batchFailurePolicy" batchFailurePolicyNamed.codec
        <*> (·.maxRpm) ~: prop "maxRpm" nat
        <*> (·.promptQueue) ~: prop "promptQueue" promptQueueConfigNamed.codec
        <*> (·.logRotation) ~: prop "logRotation" logRotationConfigNamed.codec
        <*> (·.deepseekContinueDelayMs) ~: propDefaultReq "deepseekContinueDelayMs" 3000 nat
        <*> (·.defaultTimeout) ~: prop "defaultTimeout" validMinutesDurationTsCodec

def logLevelNamed : TsNamedCodec LogLevel :=
  named relFile_ApiTypes_Frontend_GetState_Out "LogLevel" <|
    tsEnumCodec LogLevel
      | .info => "info"
      | .success => "success"
      | .warn => "warn"
      | .error => "error"

def logEntryDtoNamed : TsNamedCodec LogEntryDto :=
  named relFile_ApiTypes_Frontend_GetState_Out "LogEntryDto" <|
    object "LogEntryDto" <|
      LogEntryDto.mk
        <$> (·.ts) ~: prop "ts" string
        <*> (·.level) ~: prop "level" logLevelNamed.codec
        <*> (·.message) ~: prop "message" string

def activeTaskDtoNamed : TsNamedCodec ActiveTaskDto :=
  named relFile_ApiTypes_Frontend_GetState_Out "ActiveTaskDto" <|
    object "ActiveTaskDto" <|
      ActiveTaskDto.mk
        <$> (·.taskId) ~: prop "taskId" nat
        <*> (·.tabId) ~: prop "tabId" string
        <*> (·.lang) ~: prop "lang" string
        <*> (·.timeout) ~: prop "timeout" nat
        <*> (·.start) ~: prop "start" nat
        <*> (·.idx) ~: prop "idx" nat
        <*> (·.total) ~: prop "total" nat
        <*> (·.tail) ~: prop "tail" (array string)

def codeBlockActionNamed : TsNamedCodec CodeBlockAction :=
  named relFile_ApiTypes_Frontend_GetState_Out "CodeBlockAction" <|
    tsEnumCodec CodeBlockAction
      | .execute => "execute"
      | .write => "write"

def codeBlockResultDtoNamed : TsNamedCodec CodeBlockResultDto :=
  named relFile_ApiTypes_Frontend_GetState_Out "CodeBlockResultDto" <|
    object "CodeBlockResultDto" <|
      CodeBlockResultDto.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.blockId) ~: prop "blockId" string
        <*> (·.action) ~: prop "action" codeBlockActionNamed.codec
        <*> (·.ok) ~: prop "ok" boolean
        <*> (·.exitCode) ~: prop "exitCode" nat
        <*> (·.timedOut) ~: prop "timedOut" boolean
        <*> (·.cancelled) ~: prop "cancelled" boolean
        <*> (·.output) ~: prop "output" string
        <*> (·.lang) ~: prop "lang" string
        <*> (·.path) ~: prop "path" string
        <*> (·.formattedReply) ~: propOptional "formattedReply" string

def tabSessionDtoNamed : TsNamedCodec TabSessionDto :=
  named relFile_ApiTypes_Frontend_GetState_Out "TabSessionDto" <|
    object "TabSessionDto" <|
      TabSessionDto.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.createdAt) ~: propDefaultReq "createdAt" 0 nat
        <*> (·.provider) ~: propOptional "provider" string
        <*> (·.title) ~: prop "title" string
        <*> (·.isPrinting) ~: prop "isPrinting" boolean
        <*> (·.buttonLabel) ~: prop "buttonLabel" string
        <*> (·.promptText) ~: prop "promptText" string
        <*> (·.cwd) ~: prop "cwd" string
        <*> (·.autoExecute) ~: prop "autoExecute" boolean
        <*> (·.lastSeen) ~: prop "lastSeen" string
        <*> (·.turns) ~: prop "turns" (array extractedTurnNamed.codec)
        <*> (·.parsedTurns) ~: propDefaultReq "parsedTurns" #[] (array parsedTurnDtoNamed.codec)
        <*> (·.pendingVariantChoice) ~: prop "pendingVariantChoice" (nullable preferenceVoteDataNamed.codec)
        <*> (·.tasksCompleted) ~: prop "tasksCompleted" nat
        <*> (·.tasksFailed) ~: prop "tasksFailed" nat
        <*> (·.queueDepth) ~: prop "queueDepth" nat
        <*> (·.promptQueue) ~: prop "promptQueue" (array queuedPromptItemNamed.codec)
        <*> (·.timeoutOverride) ~: propOptional "timeoutOverride" validMinutesDurationTsCodec

def getStateOutNamed : TsNamedCodec GetStateOut :=
  named relFile_ApiTypes_Frontend_GetState_Out "GetStateOut" <|
    object "GetStateOut" <|
      GetStateOut.mk
        <$> (·.version) ~: prop "version" nat
        <*> (·.tasksCompleted) ~: prop "tasksCompleted" nat
        <*> (·.tasksFailed) ~: prop "tasksFailed" nat
        <*> (·.queueDepth) ~: prop "queueDepth" nat
        <*> (·.currentTask) ~: prop "currentTask" (nullable activeTaskDtoNamed.codec)
        <*> (·.homeDir) ~: propOptional "homeDir" string
        <*> (·.serverConfig) ~: prop "serverConfig" serverConfigDtoNamed.codec
        <*> (·.tabs) ~: prop "tabs" (array tabSessionDtoNamed.codec)
        <*> (·.logs) ~: prop "logs" (array logEntryDtoNamed.codec)
        <*> (·.codeResults) ~: prop "codeResults" (array codeBlockResultDtoNamed.codec)
        <*> (·.runningBlockIds) ~: prop "runningBlockIds" (array string)

def outDecls : List TsDecl := [
  queuedPromptItemNamed.decl,
  promptQueueConfigNamed.decl,
  logRotationConfigNamed.decl,
  batchFailurePolicyNamed.decl,
  serverConfigDtoNamed.decl,
  logLevelNamed.decl,
  logEntryDtoNamed.decl,
  activeTaskDtoNamed.decl,
  codeBlockActionNamed.decl,
  codeBlockResultDtoNamed.decl,
  tabSessionDtoNamed.decl,
  getStateOutNamed.decl
]

end ApiTypes.Frontend.GetState
