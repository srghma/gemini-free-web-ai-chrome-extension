module

public import TsJsonCodecExtra
public import ApiTypes.Extension.TabConnected.In
public import ApiTypes.Extension.TabChatUpdate.In
public import ApiTypes.Extension.TabDisconnected.In
public import ApiTypes.Extension.ExportChatJson.In

@[expose] public section

namespace ApiTypes.Extension.Envelope

open TsJsonCodecExtra
open ApiTypes.Extension.TabConnected
open ApiTypes.Extension.TabChatUpdate
open ApiTypes.Extension.TabDisconnected
open ApiTypes.Extension.ExportChatJson

inductive ExtensionWsIn where
  | tabConnected (payload : TabConnectedIn)
  | tabChatUpdate (payload : TabChatUpdateIn)
  | tabDisconnected (payload : TabDisconnectedIn)
  | exportChatJson (payload : ExportChatJsonIn)
  deriving Inhabited

def relFile_ApiTypes_Extension_Envelope_In := "extension/envelope/in.ts"

def extensionWsInNamed : TsNamedCodec ExtensionWsIn :=
  named relFile_ApiTypes_Extension_Envelope_In "ExtensionWsIn" <|
    tsTaggedEventCodec "ExtensionWsIn" "event" ExtensionWsIn
      | .tabConnected "tab_connected" => tabConnectedInNamed.codec
      | .tabChatUpdate "tab_chat_update" => tabChatUpdateInNamed.codec
      | .tabDisconnected "tab_disconnected" => tabDisconnectedInNamed.codec
      | .exportChatJson "export_chat_json" => exportChatJsonInNamed.codec

def decls : List TsDecl := [extensionWsInNamed.decl]

end ApiTypes.Extension.Envelope
