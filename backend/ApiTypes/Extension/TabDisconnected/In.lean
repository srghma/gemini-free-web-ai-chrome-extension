module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.TabDisconnected

open TsJsonCodecExtra

structure TabDisconnectedIn where
  tabId : String
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_TabDisconnected_In := "extension/tab_disconnected/in.ts"

def tabDisconnectedInNamed : TsNamedCodec TabDisconnectedIn :=
  named relFile_ApiTypes_Extension_TabDisconnected_In "TabDisconnectedIn" <|
    object "TabDisconnectedIn" <|
      withTagField "event" "tab_disconnected" <|
        TabDisconnectedIn.mk
          <$> (·.tabId) ~: prop "tabId" string

def decls : List TsDecl := [tabDisconnectedInNamed.decl]

end ApiTypes.Extension.TabDisconnected
