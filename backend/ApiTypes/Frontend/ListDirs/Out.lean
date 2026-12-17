module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.ListDirs

open TsJsonCodecExtra

private def relFile := "frontend/list_dirs/out.ts"

structure ListDirsOut where
  tabId : String
  dirs : Array String
  deriving Repr, BEq, Inhabited

def listDirsOutNamed : TsNamedCodec ListDirsOut :=
  named relFile "ListDirsOut" <|
    object "ListDirsOut" <|
      ListDirsOut.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.dirs) ~: prop "dirs" (array string)

def outDecls : List TsDecl := [listDirsOutNamed.decl]

end ApiTypes.Frontend.ListDirs
