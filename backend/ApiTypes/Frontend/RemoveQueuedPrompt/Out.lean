module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.RemoveQueuedPrompt

open TsJsonCodecExtra

private def relFile := "frontend/remove_queued_prompt/out.ts"

structure RemoveQueuedPromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def removeQueuedPromptOutNamed : TsNamedCodec RemoveQueuedPromptOut :=
  named relFile "RemoveQueuedPromptOut" <|
    object "RemoveQueuedPromptOut" <|
      RemoveQueuedPromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [removeQueuedPromptOutNamed.decl]

end ApiTypes.Frontend.RemoveQueuedPrompt
