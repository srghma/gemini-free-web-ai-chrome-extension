module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Extension.TriggerExport

open TsJsonCodecExtra

structure TriggerExportOut where
  tabId : String
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_TriggerExport_Out := "extension/trigger_export/out.ts"

def triggerExportOutNamed : TsNamedCodec TriggerExportOut :=
  named relFile_ApiTypes_Extension_TriggerExport_Out "TriggerExportOut" <|
    object "TriggerExportOut" <|
      withTagField "command" "trigger_export" <|
        TriggerExportOut.mk
          <$> (·.tabId) ~: prop "tabId" string

def decls : List TsDecl := [triggerExportOutNamed.decl]

end ApiTypes.Extension.TriggerExport
