module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.WriteBlock

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_WriteBlock_Out := "frontend/write_block/out.ts"

structure WriteBlockOut where
  ok : Bool
  error : Option String := none
  deriving Repr, BEq, Inhabited

def writeBlockOutNamed : TsNamedCodec WriteBlockOut :=
  named relFile_ApiTypes_Frontend_WriteBlock_Out "WriteBlockOut" <|
    object "WriteBlockOut" <|
      WriteBlockOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [writeBlockOutNamed.decl]

end ApiTypes.Frontend.WriteBlock
