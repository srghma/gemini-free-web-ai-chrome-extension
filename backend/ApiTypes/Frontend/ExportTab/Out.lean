module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExportTab

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ExportTab_Out := "frontend/export_tab/out.ts"

structure ExportTabOut where
  tabId : String
  ok : Bool
  filePath : Option String := none
  error : Option String := none
  deriving Repr, BEq, Inhabited

def exportTabOutNamed : TsNamedCodec ExportTabOut :=
  named relFile_ApiTypes_Frontend_ExportTab_Out "ExportTabOut" <|
    object "ExportTabOut" <|
      ExportTabOut.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.ok) ~: prop "ok" boolean
        <*> (·.filePath) ~: propOptional "filePath" string
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [exportTabOutNamed.decl]

end ApiTypes.Frontend.ExportTab
