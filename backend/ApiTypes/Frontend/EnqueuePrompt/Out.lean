module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EnqueuePrompt

open TsJsonCodecExtra

private def relFile := "frontend/enqueue_prompt/out.ts"

structure EnqueuePromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def enqueuePromptOutNamed : TsNamedCodec EnqueuePromptOut :=
  named relFile "EnqueuePromptOut" <|
    object "EnqueuePromptOut" <|
      EnqueuePromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [enqueuePromptOutNamed.decl]

end ApiTypes.Frontend.EnqueuePrompt
