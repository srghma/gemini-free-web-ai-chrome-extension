module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Common.Turn

open TsJsonCodecExtra

inductive TurnType where
  | user
  | aiThinking
  | aiChat
  | aiBoth
  deriving Repr, BEq, Inhabited

inductive TurnStatus where
  | streaming
  | completed
  deriving Repr, BEq, Inhabited

structure ExtractedCodeBlock where
  language : String
  code : String
  deriving Repr, BEq, Inhabited

structure ExtractedTurn where
  id : String
  type : TurnType
  status : TurnStatus
  userContent : Option String := none
  thinkingContent : Option String := none
  chatContent : Option String := none
  codeBlocks : Array ExtractedCodeBlock := #[]
  deriving Repr, BEq, Inhabited

inductive ParsedSegmentKind where
  | prose
  | code
  | command
  | toolCalls
  | ignorePrev
  deriving Repr, BEq, Inhabited

structure ParsedTurnSegmentDto where
  id : String
  kind : ParsedSegmentKind
  text : String
  language : String := ""
  detectedPath : Option String := none
  execLang : Option String := none
  toolCommandCount : Nat := 0
  isBatchExecutable : Bool := false
  deriving Repr, BEq, Inhabited

structure ParsedTurnDto where
  turnId : String
  segments : Array ParsedTurnSegmentDto := #[]
  batchCommandCount : Nat := 0
  extractableFileCount : Nat := 0
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Common_Turn_Types := "common/turn/types.ts"

def turnTypeNamed : TsNamedCodec TurnType :=
  named relFile_ApiTypes_Common_Turn_Types "TurnType" <|
    tsEnumCodec TurnType
      | .user => "user"
      | .aiThinking => "ai_thinking"
      | .aiChat => "ai_chat"
      | .aiBoth => "ai_both"

def turnStatusNamed : TsNamedCodec TurnStatus :=
  named relFile_ApiTypes_Common_Turn_Types "TurnStatus" <|
    tsEnumCodec TurnStatus
      | .streaming => "streaming"
      | .completed => "completed"

def extractedCodeBlockNamed : TsNamedCodec ExtractedCodeBlock :=
  named relFile_ApiTypes_Common_Turn_Types "ExtractedCodeBlock" <|
    object "ExtractedCodeBlock" <|
      ExtractedCodeBlock.mk
        <$> (·.language) ~: prop "language" string
        <*> (·.code) ~: prop "code" string

def extractedTurnNamed : TsNamedCodec ExtractedTurn :=
  named relFile_ApiTypes_Common_Turn_Types "ExtractedTurn" <|
    object "ExtractedTurn" <|
      ExtractedTurn.mk
        <$> (·.id) ~: prop "id" string
        <*> (·.type) ~: prop "type" turnTypeNamed.codec
        <*> (·.status) ~: prop "status" turnStatusNamed.codec
        <*> (·.userContent) ~: propOptional "userContent" string
        <*> (·.thinkingContent) ~: propOptional "thinkingContent" string
        <*> (·.chatContent) ~: propOptional "chatContent" string
        <*> (·.codeBlocks) ~: propDefaultReq "codeBlocks" #[] (array extractedCodeBlockNamed.codec)

def parsedSegmentKindNamed : TsNamedCodec ParsedSegmentKind :=
  named relFile_ApiTypes_Common_Turn_Types "ParsedSegmentKind" <|
    tsEnumCodec ParsedSegmentKind
      | .prose => "prose"
      | .code => "code"
      | .command => "command"
      | .toolCalls => "tool_calls"
      | .ignorePrev => "ignore_prev"

def parsedTurnSegmentDtoNamed : TsNamedCodec ParsedTurnSegmentDto :=
  named relFile_ApiTypes_Common_Turn_Types "ParsedTurnSegmentDto" <|
    object "ParsedTurnSegmentDto" <|
      ParsedTurnSegmentDto.mk
        <$> (·.id) ~: prop "id" string
        <*> (·.kind) ~: prop "kind" parsedSegmentKindNamed.codec
        <*> (·.text) ~: prop "text" string
        <*> (·.language) ~: propDefaultReq "language" "" string
        <*> (·.detectedPath) ~: propOptional "detectedPath" string
        <*> (·.execLang) ~: propOptional "execLang" string
        <*> (·.toolCommandCount) ~: propDefaultReq "toolCommandCount" 0 nat
        <*> (·.isBatchExecutable) ~: propDefaultReq "isBatchExecutable" false boolean

def parsedTurnDtoNamed : TsNamedCodec ParsedTurnDto :=
  named relFile_ApiTypes_Common_Turn_Types "ParsedTurnDto" <|
    object "ParsedTurnDto" <|
      ParsedTurnDto.mk
        <$> (·.turnId) ~: prop "turnId" string
        <*> (·.segments) ~: propDefaultReq "segments" #[] (array parsedTurnSegmentDtoNamed.codec)
        <*> (·.batchCommandCount) ~: propDefaultReq "batchCommandCount" 0 nat
        <*> (·.extractableFileCount) ~: propDefaultReq "extractableFileCount" 0 nat

def decls : List TsDecl := [
  turnTypeNamed.decl,
  turnStatusNamed.decl,
  extractedCodeBlockNamed.decl,
  extractedTurnNamed.decl,
  parsedSegmentKindNamed.decl,
  parsedTurnSegmentDtoNamed.decl,
  parsedTurnDtoNamed.decl
]

end ApiTypes.Common.Turn
