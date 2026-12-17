module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EditTurn

open TsJsonCodecExtra

private def relFile := "frontend/edit_turn/out.ts"

structure EditTurnOut where
  ok : Bool
  deriving Repr, BEq, Inhabited

def editTurnOutNamed : TsNamedCodec EditTurnOut :=
  named relFile "EditTurnOut" <|
    object "EditTurnOut" <|
      EditTurnOut.mk
        <$> (·.ok) ~: prop "ok" boolean

def outDecls : List TsDecl := [editTurnOutNamed.decl]

end ApiTypes.Frontend.EditTurn
