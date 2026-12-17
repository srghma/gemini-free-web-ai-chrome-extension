module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ClearPromptQueue

open TsJsonCodecExtra

private def relFile := "frontend/clear_prompt_queue/out.ts"

structure ClearPromptQueueOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def clearPromptQueueOutNamed : TsNamedCodec ClearPromptQueueOut :=
  named relFile "ClearPromptQueueOut" <|
    object "ClearPromptQueueOut" <|
      ClearPromptQueueOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [clearPromptQueueOutNamed.decl]

end ApiTypes.Frontend.ClearPromptQueue
