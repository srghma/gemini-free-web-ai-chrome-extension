module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SubmitPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SubmitPrompt_In := "frontend/submit_prompt/in.ts"

structure SubmitPromptIn where
  tabId : String
  text : String
  deriving Repr, BEq, Inhabited

def submitPromptInNamed : TsNamedCodec SubmitPromptIn :=
  named relFile_ApiTypes_Frontend_SubmitPrompt_In "SubmitPromptIn" <|
    object "SubmitPromptIn" <|
      SubmitPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.text) ~: prop "text" string

def inDecls : List TsDecl := [submitPromptInNamed.decl]

end ApiTypes.Frontend.SubmitPrompt
