module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.RemoveQueuedPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_RemoveQueuedPrompt_In := "frontend/remove_queued_prompt/in.ts"

structure RemoveQueuedPromptIn where
  tabId : String
  id : String
  deriving Repr, BEq, Inhabited

def removeQueuedPromptInNamed : TsNamedCodec RemoveQueuedPromptIn :=
  named relFile_ApiTypes_Frontend_RemoveQueuedPrompt_In "RemoveQueuedPromptIn" <|
    object "RemoveQueuedPromptIn" <|
      RemoveQueuedPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.id) ~: prop "id" string

def inDecls : List TsDecl := [removeQueuedPromptInNamed.decl]

end ApiTypes.Frontend.RemoveQueuedPrompt
