module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.WriteBlock

open TsJsonCodecExtra

private def relFile := "frontend/write_block/in.ts"

structure WriteBlockIn where
  tabId : String
  blockId : String
  path : String
  code : String
  deriving Repr, BEq, Inhabited

def writeBlockInNamed : TsNamedCodec WriteBlockIn :=
  named relFile "WriteBlockIn" <|
    object "WriteBlockIn" <|
      WriteBlockIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.blockId) ~: prop "blockId" string
        <*> (·.path) ~: prop "path" string
        <*> (·.code) ~: prop "code" string

def inDecls : List TsDecl := [writeBlockInNamed.decl]

end ApiTypes.Frontend.WriteBlock
