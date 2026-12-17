module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.TabDisconnected

open TsJsonCodecExtra

structure TabDisconnectedIn where
  tabId : String
  deriving Repr, BEq, Inhabited

private def relFile := "extension/tab_disconnected/in.ts"

def tabDisconnectedInNamed : TsNamedCodec TabDisconnectedIn :=
  named relFile "TabDisconnectedIn" <|
    object "TabDisconnectedIn" <|
      withTagField "event" "tab_disconnected" <|
        TabDisconnectedIn.mk
          <$> (·.tabId) ~: prop "tabId" string

def decls : List TsDecl := [tabDisconnectedInNamed.decl]

end ApiTypes.Extension.TabDisconnected
