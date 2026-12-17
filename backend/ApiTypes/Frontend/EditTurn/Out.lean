module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EditTurn

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_EditTurn_Out := "frontend/edit_turn/out.ts"

structure EditTurnOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def editTurnOutNamed : TsNamedCodec EditTurnOut :=
  named relFile_ApiTypes_Frontend_EditTurn_Out "EditTurnOut" <|
    object "EditTurnOut" <|
      EditTurnOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [editTurnOutNamed.decl]

end ApiTypes.Frontend.EditTurn
