module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SubmitPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SubmitPrompt_Out := "frontend/submit_prompt/out.ts"

structure SubmitPromptOut where
  ok : Bool
  error : Option String := none
  deriving Repr, BEq, Inhabited

def submitPromptOutNamed : TsNamedCodec SubmitPromptOut :=
  named relFile_ApiTypes_Frontend_SubmitPrompt_Out "SubmitPromptOut" <|
    object "SubmitPromptOut" <|
      SubmitPromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [submitPromptOutNamed.decl]

end ApiTypes.Frontend.SubmitPrompt
