module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EnqueuePrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_EnqueuePrompt_Out := "frontend/enqueue_prompt/out.ts"

structure EnqueuePromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def enqueuePromptOutNamed : TsNamedCodec EnqueuePromptOut :=
  named relFile_ApiTypes_Frontend_EnqueuePrompt_Out "EnqueuePromptOut" <|
    object "EnqueuePromptOut" <|
      EnqueuePromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [enqueuePromptOutNamed.decl]

end ApiTypes.Frontend.EnqueuePrompt
