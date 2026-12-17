module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.EditTurn

open TsJsonCodecExtra

private def relFile := "frontend/edit_turn/in.ts"

structure EditTurnIn where
  tabId : String
  turnId : String
  chatContent : String
  deriving Repr, BEq, Inhabited

def editTurnInNamed : TsNamedCodec EditTurnIn :=
  named relFile "EditTurnIn" <|
    object "EditTurnIn" <|
      EditTurnIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string
        <*> (·.chatContent) ~: prop "chatContent" string

def inDecls : List TsDecl := [editTurnInNamed.decl]

end ApiTypes.Frontend.EditTurn
