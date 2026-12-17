module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ClearPromptQueue

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ClearPromptQueue_In := "frontend/clear_prompt_queue/in.ts"

structure ClearPromptQueueIn where
  tabId : String
  deriving Repr, BEq, Inhabited

def clearPromptQueueInNamed : TsNamedCodec ClearPromptQueueIn :=
  named relFile_ApiTypes_Frontend_ClearPromptQueue_In "ClearPromptQueueIn" <|
    object "ClearPromptQueueIn" <|
      ClearPromptQueueIn.mk
        <$> (·.tabId) ~: prop "tabId" string

def inDecls : List TsDecl := [clearPromptQueueInNamed.decl]

end ApiTypes.Frontend.ClearPromptQueue
