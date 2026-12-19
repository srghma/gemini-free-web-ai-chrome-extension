module

public import TsJsonCodecExtra
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types
public import ApiTypes.Frontend.GetState.GlobalSettings

@[expose] public section

namespace ApiTypes.Frontend.GetState

open TsJsonCodecExtra
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote
open AiResponseParser

def chatSettingsValidMinutesTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

structure QueuedPromptItem where
  id : String
  text : String
  createdAt : String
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
  promptQueueDelayMs : Option Nat := none
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Frontend_ChatSettings := "frontend/settings/chat.ts"

def queuedPromptItemNamed : TsNamedCodec QueuedPromptItem :=
  named relFile_ApiTypes_Frontend_ChatSettings "QueuedPromptItem" <|
    object "QueuedPromptItem" <|
      QueuedPromptItem.mk
        <$> (·.id) ~: prop "id" string
        <*> (·.text) ~: prop "text" string
        <*> (·.createdAt) ~: prop "createdAt" string

def tabSessionDtoNamed : TsNamedCodec TabSessionDto :=
  named relFile_ApiTypes_Frontend_ChatSettings "TabSessionDto" <|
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
        <*> (·.timeoutOverride) ~: propOptional "timeoutOverride" chatSettingsValidMinutesTsCodec
        <*> (·.promptQueueDelayMs) ~: propOptional "promptQueueDelayMs" nat

def chatSettingsOutDecls : List TsDecl := [
  queuedPromptItemNamed.decl,
  tabSessionDtoNamed.decl
]

end ApiTypes.Frontend.GetState
