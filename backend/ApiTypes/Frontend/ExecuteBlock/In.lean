import TsJsonCodecExtra

namespace ApiTypes.Frontend.ExecuteBlock

open TsJsonCodecExtra

private def relFile := "frontend/execute_block/in.ts"

structure ExecuteBlockIn where
  tabId : String
  blockId : String
  lang : String
  code : String
  autoSubmit : Bool := false
  deriving Repr, BEq, Inhabited

def executeBlockInNamed : TsNamedCodec ExecuteBlockIn :=
  named relFile "ExecuteBlockIn" <|
    object "ExecuteBlockIn" <|
      ExecuteBlockIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.blockId) ~: prop "blockId" string
        <*> (·.lang) ~: prop "lang" string
        <*> (·.code) ~: prop "code" string
        <*> (·.autoSubmit) ~: propDefault "autoSubmit" false boolean

def inDecls : List TsDecl := [executeBlockInNamed.decl]

end ApiTypes.Frontend.ExecuteBlock
