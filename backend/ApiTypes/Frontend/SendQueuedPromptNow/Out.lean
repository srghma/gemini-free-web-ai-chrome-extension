module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SendQueuedPromptNow

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SendQueuedPromptNow_Out := "frontend/send_queued_prompt_now/out.ts"

structure SendQueuedPromptNowOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def sendQueuedPromptNowOutNamed : TsNamedCodec SendQueuedPromptNowOut :=
  named relFile_ApiTypes_Frontend_SendQueuedPromptNow_Out "SendQueuedPromptNowOut" <|
    object "SendQueuedPromptNowOut" <|
      SendQueuedPromptNowOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [sendQueuedPromptNowOutNamed.decl]

end ApiTypes.Frontend.SendQueuedPromptNow
