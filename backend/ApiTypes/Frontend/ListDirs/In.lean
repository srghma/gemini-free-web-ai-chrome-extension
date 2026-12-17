module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ListDirs

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_ListDirs_In := "frontend/list_dirs/in.ts"

structure ListDirsIn where
  tabId : String
  partialPath : String
  deriving Repr, BEq, Inhabited

def listDirsInNamed : TsNamedCodec ListDirsIn :=
  named relFile_ApiTypes_Frontend_ListDirs_In "ListDirsIn" <|
    object "ListDirsIn" <|
      ListDirsIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.partialPath) ~: prop "partial" string

def inDecls : List TsDecl := [listDirsInNamed.decl]

end ApiTypes.Frontend.ListDirs
