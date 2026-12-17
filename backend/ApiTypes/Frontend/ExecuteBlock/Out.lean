module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExecuteBlock

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ExecuteBlock_Out := "frontend/execute_block/out.ts"

structure ExecuteBlockOut where
  ok : Bool
  error : Option String := none
  deriving Repr, BEq, Inhabited

def executeBlockOutNamed : TsNamedCodec ExecuteBlockOut :=
  named relFile_ApiTypes_Frontend_ExecuteBlock_Out "ExecuteBlockOut" <|
    object "ExecuteBlockOut" <|
      ExecuteBlockOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [executeBlockOutNamed.decl]

end ApiTypes.Frontend.ExecuteBlock
