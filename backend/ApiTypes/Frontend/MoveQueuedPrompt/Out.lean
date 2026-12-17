module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.MoveQueuedPrompt

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_MoveQueuedPrompt_Out := "frontend/move_queued_prompt/out.ts"

structure MoveQueuedPromptOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def moveQueuedPromptOutNamed : TsNamedCodec MoveQueuedPromptOut :=
  named relFile_ApiTypes_Frontend_MoveQueuedPrompt_Out "MoveQueuedPromptOut" <|
    object "MoveQueuedPromptOut" <|
      MoveQueuedPromptOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [moveQueuedPromptOutNamed.decl]

end ApiTypes.Frontend.MoveQueuedPrompt
