module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.PlanExtract

open TsJsonCodecExtra

private def relFile := "frontend/plan_extract/in.ts"

structure PlanExtractIn where
  tabId : String
  turnId : String
  deriving Repr, BEq, Inhabited

def planExtractInNamed : TsNamedCodec PlanExtractIn :=
  named relFile "PlanExtractIn" <|
    object "PlanExtractIn" <|
      PlanExtractIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string

def inDecls : List TsDecl := [planExtractInNamed.decl]

end ApiTypes.Frontend.PlanExtract
