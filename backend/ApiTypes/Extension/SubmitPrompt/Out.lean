module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.SubmitPrompt

open TsJsonCodecExtra

structure SubmitPromptOut where
  tabId : String
  text : String
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_SubmitPrompt_Out := "extension/submit_prompt/out.ts"

def submitPromptOutNamed : TsNamedCodec SubmitPromptOut :=
  named relFile_ApiTypes_Extension_SubmitPrompt_Out "SubmitPromptOut" <|
    object "SubmitPromptOut" <|
      withTagField "command" "submit_prompt" <|
        SubmitPromptOut.mk
          <$> (·.tabId) ~: prop "tabId" string
          <*> (·.text) ~: prop "text" string

def decls : List TsDecl := [submitPromptOutNamed.decl]

end ApiTypes.Extension.SubmitPrompt
