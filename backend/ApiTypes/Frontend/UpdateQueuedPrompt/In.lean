module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.UpdateQueuedPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_UpdateQueuedPrompt_In := "frontend/update_queued_prompt/in.ts"

structure UpdateQueuedPromptIn where
  tabId : String
  id : String
  text : String
  deriving Repr, BEq, Inhabited

def updateQueuedPromptInNamed : TsNamedCodec UpdateQueuedPromptIn :=
  named relFile_ApiTypes_Frontend_UpdateQueuedPrompt_In "UpdateQueuedPromptIn" <|
    object "UpdateQueuedPromptIn" <|
      UpdateQueuedPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.id) ~: prop "id" string
        <*> (·.text) ~: prop "text" string

def inDecls : List TsDecl := [updateQueuedPromptInNamed.decl]

end ApiTypes.Frontend.UpdateQueuedPrompt
