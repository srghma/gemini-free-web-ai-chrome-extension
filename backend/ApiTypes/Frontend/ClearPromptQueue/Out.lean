module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ClearPromptQueue

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ClearPromptQueue_Out := "frontend/clear_prompt_queue/out.ts"

structure ClearPromptQueueOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def clearPromptQueueOutNamed : TsNamedCodec ClearPromptQueueOut :=
  named relFile_ApiTypes_Frontend_ClearPromptQueue_Out "ClearPromptQueueOut" <|
    object "ClearPromptQueueOut" <|
      ClearPromptQueueOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [clearPromptQueueOutNamed.decl]

end ApiTypes.Frontend.ClearPromptQueue
