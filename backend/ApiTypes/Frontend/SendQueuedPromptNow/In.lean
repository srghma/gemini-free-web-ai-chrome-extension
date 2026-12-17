module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SendQueuedPromptNow

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SendQueuedPromptNow_In := "frontend/send_queued_prompt_now/in.ts"

structure SendQueuedPromptNowIn where
  tabId : String
  id : String
  deriving Repr, BEq, Inhabited

def sendQueuedPromptNowInNamed : TsNamedCodec SendQueuedPromptNowIn :=
  named relFile_ApiTypes_Frontend_SendQueuedPromptNow_In "SendQueuedPromptNowIn" <|
    object "SendQueuedPromptNowIn" <|
      SendQueuedPromptNowIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.id) ~: prop "id" string

def inDecls : List TsDecl := [sendQueuedPromptNowInNamed.decl]

end ApiTypes.Frontend.SendQueuedPromptNow
