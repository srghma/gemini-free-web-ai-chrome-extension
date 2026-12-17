import TsJsonCodecExtra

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

private def relFile := "common/turn/types.ts"

def turnTypeNamed : TsNamedCodec TurnType :=
  named relFile "TurnType" <|
    tsEnumCodec TurnType
      | .user => "user"
      | .aiThinking => "ai_thinking"
      | .aiChat => "ai_chat"
      | .aiBoth => "ai_both"

def turnStatusNamed : TsNamedCodec TurnStatus :=
  named relFile "TurnStatus" <|
    tsEnumCodec TurnStatus
      | .streaming => "streaming"
      | .completed => "completed"

def extractedCodeBlockNamed : TsNamedCodec ExtractedCodeBlock :=
  named relFile "ExtractedCodeBlock" <|
    object "ExtractedCodeBlock" <|
      ExtractedCodeBlock.mk
        <$> (·.language) ~: prop "language" string
        <*> (·.code) ~: prop "code" string

def extractedTurnNamed : TsNamedCodec ExtractedTurn :=
  named relFile "ExtractedTurn" <|
    object "ExtractedTurn" <|
      ExtractedTurn.mk
        <$> (·.id) ~: prop "id" string
        <*> (·.type) ~: prop "type" turnTypeNamed.codec
        <*> (·.status) ~: prop "status" turnStatusNamed.codec
        <*> (·.userContent) ~: propOptional "userContent" string
        <*> (·.thinkingContent) ~: propOptional "thinkingContent" string
        <*> (·.chatContent) ~: propOptional "chatContent" string
        <*> (·.codeBlocks) ~: propDefaultReq "codeBlocks" #[] (array extractedCodeBlockNamed.codec)

def decls : List TsDecl := [
  turnTypeNamed.decl,
  turnStatusNamed.decl,
  extractedCodeBlockNamed.decl,
  extractedTurnNamed.decl
]

end ApiTypes.Common.Turn
