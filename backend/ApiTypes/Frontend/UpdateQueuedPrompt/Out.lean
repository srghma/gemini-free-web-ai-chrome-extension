module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.UpdateQueuedPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_UpdateQueuedPrompt_Out := "frontend/update_queued_prompt/out.ts"

structure UpdateQueuedPromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def updateQueuedPromptOutNamed : TsNamedCodec UpdateQueuedPromptOut :=
  named relFile_ApiTypes_Frontend_UpdateQueuedPrompt_Out "UpdateQueuedPromptOut" <|
    object "UpdateQueuedPromptOut" <|
      UpdateQueuedPromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [updateQueuedPromptOutNamed.decl]

end ApiTypes.Frontend.UpdateQueuedPrompt
