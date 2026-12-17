module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetAutoExecute

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_SetAutoExecute_Out := "frontend/set_auto_execute/out.ts"

structure SetAutoExecuteOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def setAutoExecuteOutNamed : TsNamedCodec SetAutoExecuteOut :=
  named relFile_ApiTypes_Frontend_SetAutoExecute_Out "SetAutoExecuteOut" <|
    object "SetAutoExecuteOut" <|
      SetAutoExecuteOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [setAutoExecuteOutNamed.decl]

end ApiTypes.Frontend.SetAutoExecute
