module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.PlanExtract

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_PlanExtract_In := "frontend/plan_extract/in.ts"

structure PlanExtractIn where
  tabId : String
  turnId : String
  deriving Repr, BEq, Inhabited

def planExtractInNamed : TsNamedCodec PlanExtractIn :=
  named relFile_ApiTypes_Frontend_PlanExtract_In "PlanExtractIn" <|
    object "PlanExtractIn" <|
      PlanExtractIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string

def inDecls : List TsDecl := [planExtractInNamed.decl]

end ApiTypes.Frontend.PlanExtract
