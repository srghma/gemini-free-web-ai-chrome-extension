module

public import TsJsonCodecExtra
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types
public import AiResponseParser.ValidMinutesDuration.JsonCodec
public import ApiTypes.Frontend.GetState.GlobalSettings
public import ApiTypes.Frontend.GetState.ChatSettings

@[expose] public section

namespace ApiTypes.Frontend.GetState

open TsJsonCodecExtra
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open AiResponseParser

def validMinutesDurationTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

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
  logLevelNamed.decl,
  logEntryDtoNamed.decl,
  activeTaskDtoNamed.decl,
  codeBlockActionNamed.decl,
  codeBlockResultDtoNamed.decl,
  getStateOutNamed.decl
]

end ApiTypes.Frontend.GetState
