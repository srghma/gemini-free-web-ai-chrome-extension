module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EnqueuePrompt

open TsJsonCodecExtra

private def relFile := "frontend/enqueue_prompt/in.ts"

structure EnqueuePromptIn where
  tabId : String
  text : String
  deriving Repr, BEq, Inhabited

def enqueuePromptInNamed : TsNamedCodec EnqueuePromptIn :=
  named relFile "EnqueuePromptIn" <|
    object "EnqueuePromptIn" <|
      EnqueuePromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.text) ~: prop "text" string

def inDecls : List TsDecl := [enqueuePromptInNamed.decl]

end ApiTypes.Frontend.EnqueuePrompt
