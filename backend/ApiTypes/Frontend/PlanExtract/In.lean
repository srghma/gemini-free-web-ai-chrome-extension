import TsJsonCodecExtra

namespace ApiTypes.Frontend.PlanExtract

open TsJsonCodecExtra

private def relFile := "frontend/plan_extract/in.ts"

structure ExtractFileInput where
  relativePath : String
  content : String
  deriving Repr, BEq, Inhabited

structure PlanExtractIn where
  tabId : String
  items : Array ExtractFileInput
  deriving Repr, BEq, Inhabited

def extractFileInputNamed : TsNamedCodec ExtractFileInput :=
  named relFile "ExtractFileInput" <|
    object "ExtractFileInput" <|
      ExtractFileInput.mk
        <$> (·.relativePath) ~: prop "relativePath" string
        <*> (·.content) ~: prop "content" string

def planExtractInNamed : TsNamedCodec PlanExtractIn :=
  named relFile "PlanExtractIn" <|
    object "PlanExtractIn" <|
      PlanExtractIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.items) ~: prop "items" (array extractFileInputNamed.codec)

def inDecls : List TsDecl := [extractFileInputNamed.decl, planExtractInNamed.decl]

end ApiTypes.Frontend.PlanExtract
