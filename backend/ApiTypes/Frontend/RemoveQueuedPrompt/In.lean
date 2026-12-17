module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.RemoveQueuedPrompt

open TsJsonCodecExtra

private def relFile := "frontend/remove_queued_prompt/in.ts"

structure RemoveQueuedPromptIn where
  tabId : String
  id : String
  deriving Repr, BEq, Inhabited

def removeQueuedPromptInNamed : TsNamedCodec RemoveQueuedPromptIn :=
  named relFile "RemoveQueuedPromptIn" <|
    object "RemoveQueuedPromptIn" <|
      RemoveQueuedPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.id) ~: prop "id" string

def inDecls : List TsDecl := [removeQueuedPromptInNamed.decl]

end ApiTypes.Frontend.RemoveQueuedPrompt
