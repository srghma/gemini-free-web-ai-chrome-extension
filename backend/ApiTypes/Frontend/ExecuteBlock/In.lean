module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExecuteBlock

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ExecuteBlock_In := "frontend/execute_block/in.ts"

structure ExecuteBlockIn where
  tabId : String
  turnId : String
  blockId : String
  autoSubmit : Bool := false
  deriving Repr, BEq, Inhabited

def executeBlockInNamed : TsNamedCodec ExecuteBlockIn :=
  named relFile_ApiTypes_Frontend_ExecuteBlock_In "ExecuteBlockIn" <|
    object "ExecuteBlockIn" <|
      ExecuteBlockIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string
        <*> (·.blockId) ~: prop "blockId" string
        <*> (·.autoSubmit) ~: propDefault "autoSubmit" false boolean

def inDecls : List TsDecl := [executeBlockInNamed.decl]

end ApiTypes.Frontend.ExecuteBlock
