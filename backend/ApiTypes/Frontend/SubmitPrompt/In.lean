module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SubmitPrompt

open TsJsonCodecExtra

private def relFile := "frontend/submit_prompt/in.ts"

structure SubmitPromptIn where
  tabId : String
  text : String
  deriving Repr, BEq, Inhabited

def submitPromptInNamed : TsNamedCodec SubmitPromptIn :=
  named relFile "SubmitPromptIn" <|
    object "SubmitPromptIn" <|
      SubmitPromptIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.text) ~: prop "text" string

def inDecls : List TsDecl := [submitPromptInNamed.decl]

end ApiTypes.Frontend.SubmitPrompt
