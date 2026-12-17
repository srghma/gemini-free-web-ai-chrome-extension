module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.MoveQueuedPrompt

open TsJsonCodecExtra

private def relFile := "frontend/move_queued_prompt/out.ts"

structure MoveQueuedPromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def moveQueuedPromptOutNamed : TsNamedCodec MoveQueuedPromptOut :=
  named relFile "MoveQueuedPromptOut" <|
    object "MoveQueuedPromptOut" <|
      MoveQueuedPromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [moveQueuedPromptOutNamed.decl]

end ApiTypes.Frontend.MoveQueuedPrompt
