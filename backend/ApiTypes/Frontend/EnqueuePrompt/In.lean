module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EnqueuePrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_EnqueuePrompt_In := "frontend/enqueue_prompt/in.ts"

structure EnqueuePromptIn where
  tabId : String
  text : String
  deriving Repr, BEq, Inhabited

def enqueuePromptInNamed : TsNamedCodec EnqueuePromptIn :=
  named relFile_ApiTypes_Frontend_EnqueuePrompt_In "EnqueuePromptIn" <|
    object "EnqueuePromptIn" <|
      EnqueuePromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.text) ~: prop "text" string

def inDecls : List TsDecl := [enqueuePromptInNamed.decl]

end ApiTypes.Frontend.EnqueuePrompt
