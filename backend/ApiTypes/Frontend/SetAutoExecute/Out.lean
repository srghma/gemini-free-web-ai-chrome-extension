module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.SetAutoExecute

open TsJsonCodecExtra

private def relFile := "frontend/set_auto_execute/out.ts"

structure SetAutoExecuteOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def setAutoExecuteOutNamed : TsNamedCodec SetAutoExecuteOut :=
  named relFile "SetAutoExecuteOut" <|
    object "SetAutoExecuteOut" <|
      SetAutoExecuteOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [setAutoExecuteOutNamed.decl]

end ApiTypes.Frontend.SetAutoExecute
