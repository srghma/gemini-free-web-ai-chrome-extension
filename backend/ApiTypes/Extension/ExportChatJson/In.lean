module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.ExportChatJson

open TsJsonCodecExtra

structure ExportChatJsonIn where
  tabId : String
  exportJson : Lean.Json
  deriving Inhabited

private def relFile := "extension/export_chat_json/in.ts"

def exportChatJsonInNamed : TsNamedCodec ExportChatJsonIn :=
  named relFile "ExportChatJsonIn" <|
    object "ExportChatJsonIn" <|
      withTagField "event" "export_chat_json" <|
        ExportChatJsonIn.mk
          <$> (·.tabId) ~: prop "tabId" string
          <*> (·.exportJson) ~: prop "exportJson" json

def decls : List TsDecl := [exportChatJsonInNamed.decl]

end ApiTypes.Extension.ExportChatJson
