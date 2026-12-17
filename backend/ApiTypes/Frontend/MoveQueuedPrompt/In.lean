module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.MoveQueuedPrompt

open TsJsonCodecExtra

private def relFile := "frontend/move_queued_prompt/in.ts"

inductive MoveDirection where
  | up
  | down
  deriving Repr, BEq, Inhabited

structure MoveQueuedPromptIn where
  tabId : String
  id : String
  direction : MoveDirection
  deriving Repr, BEq, Inhabited

def moveDirectionNamed : TsNamedCodec MoveDirection :=
  named relFile "MoveDirection" <|
    tsEnumCodec MoveDirection
      | .up => "up"
      | .down => "down"

def moveQueuedPromptInNamed : TsNamedCodec MoveQueuedPromptIn :=
  named relFile "MoveQueuedPromptIn" <|
    object "MoveQueuedPromptIn" <|
      MoveQueuedPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.id) ~: prop "id" string
        <*> (·.direction) ~: prop "direction" moveDirectionNamed.codec

def inDecls : List TsDecl := [moveDirectionNamed.decl, moveQueuedPromptInNamed.decl]

end ApiTypes.Frontend.MoveQueuedPrompt
