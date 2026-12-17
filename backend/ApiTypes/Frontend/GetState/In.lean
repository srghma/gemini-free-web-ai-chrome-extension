import TsJsonCodecExtra

namespace ApiTypes.Frontend.GetState

open TsJsonCodecExtra

structure GetStateIn where
  since : Option Nat := none
  deriving Repr, BEq, Inhabited

private def relFile := "frontend/get_state/in.ts"

def getStateInNamed : TsNamedCodec GetStateIn :=
  named relFile "GetStateIn" <|
    object "GetStateIn" <|
      GetStateIn.mk
        <$> (·.since) ~: propOptional "since" nat

def inDecls : List TsDecl := [getStateInNamed.decl]

end ApiTypes.Frontend.GetState
