module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ExportTab

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ExportTab_In := "frontend/export_tab/in.ts"

structure ExportTabIn where
  tabId : String
  deriving Repr, BEq, Inhabited

def exportTabInNamed : TsNamedCodec ExportTabIn :=
  named relFile_ApiTypes_Frontend_ExportTab_In "ExportTabIn" <|
    object "ExportTabIn" <|
      ExportTabIn.mk
        <$> (·.tabId) ~: prop "tabId" string

def inDecls : List TsDecl := [exportTabInNamed.decl]

end ApiTypes.Frontend.ExportTab
