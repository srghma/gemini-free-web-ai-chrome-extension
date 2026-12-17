module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetAutoExecute

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SetAutoExecute_In := "frontend/set_auto_execute/in.ts"

structure SetAutoExecuteIn where
  tabId : String
  autoExecute : Bool
  deriving Repr, BEq, Inhabited

def setAutoExecuteInNamed : TsNamedCodec SetAutoExecuteIn :=
  named relFile_ApiTypes_Frontend_SetAutoExecute_In "SetAutoExecuteIn" <|
    object "SetAutoExecuteIn" <|
      SetAutoExecuteIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.autoExecute) ~: prop "autoExecute" boolean

def inDecls : List TsDecl := [setAutoExecuteInNamed.decl]

end ApiTypes.Frontend.SetAutoExecute
