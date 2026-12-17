module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExportTab

open TsJsonCodecExtra

private def relFile := "frontend/export_tab/out.ts"

structure ExportTabOut where
  ok : Bool
  filePath : Option String := none
  error : Option String := none
  deriving Repr, BEq, Inhabited

def exportTabOutNamed : TsNamedCodec ExportTabOut :=
  named relFile "ExportTabOut" <|
    object "ExportTabOut" <|
      ExportTabOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.filePath) ~: propOptional "filePath" string
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [exportTabOutNamed.decl]

end ApiTypes.Frontend.ExportTab
