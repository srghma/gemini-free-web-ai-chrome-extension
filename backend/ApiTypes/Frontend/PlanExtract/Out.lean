module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.PlanExtract

open TsJsonCodecExtra

private def relFile := "frontend/plan_extract/out.ts"

inductive ExtractAction where
  | create
  | update
  | unchanged
  | error
  deriving Repr, BEq, Inhabited

structure PlannedWriteItem where
  relativePath : String
  fullPath : String
  content : String
  normalizedNewContent : String
  existingContent : String
  action : ExtractAction
  sizeBytes : Nat
  deriving Repr, BEq, Inhabited

structure PlanExtractOut where
  tabId : String
  items : Array PlannedWriteItem
  deriving Repr, BEq, Inhabited

def extractActionNamed : TsNamedCodec ExtractAction :=
  named relFile "ExtractAction" <|
    tsEnumCodec ExtractAction
      | .create => "CREATE"
      | .update => "UPDATE"
      | .unchanged => "UNCHANGED"
      | .error => "ERROR"

def plannedWriteItemNamed : TsNamedCodec PlannedWriteItem :=
  named relFile "PlannedWriteItem" <|
    object "PlannedWriteItem" <|
      PlannedWriteItem.mk
        <$> (·.relativePath) ~: prop "relativePath" string
        <*> (·.fullPath) ~: prop "fullPath" string
        <*> (·.content) ~: prop "content" string
        <*> (·.normalizedNewContent) ~: prop "normalizedNewContent" string
        <*> (·.existingContent) ~: prop "existingContent" string
        <*> (·.action) ~: prop "action" extractActionNamed.codec
        <*> (·.sizeBytes) ~: prop "sizeBytes" nat

def planExtractOutNamed : TsNamedCodec PlanExtractOut :=
  named relFile "PlanExtractOut" <|
    object "PlanExtractOut" <|
      PlanExtractOut.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.items) ~: prop "items" (array plannedWriteItemNamed.codec)

def outDecls : List TsDecl := [
  extractActionNamed.decl,
  plannedWriteItemNamed.decl,
  planExtractOutNamed.decl
]

end ApiTypes.Frontend.PlanExtract
