module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExecuteBlock

open TsJsonCodecExtra

private def relFile := "frontend/execute_block/out.ts"

structure ExecuteBlockOut where
  ok : Bool
  error : Option String := none
  deriving Repr, BEq, Inhabited

def executeBlockOutNamed : TsNamedCodec ExecuteBlockOut :=
  named relFile "ExecuteBlockOut" <|
    object "ExecuteBlockOut" <|
      ExecuteBlockOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [executeBlockOutNamed.decl]

end ApiTypes.Frontend.ExecuteBlock
