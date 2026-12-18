module

public import TsJsonCodecExtra
public import ApiTypes.Frontend.GetState.Out

@[expose] public section

namespace ApiTypes.Extension.ServerConfig

open TsJsonCodecExtra
open ApiTypes.Frontend.GetState

/-- Pushes the current ServerConfigDto to a connected extension tab so it can
apply extension-relevant settings (e.g. deepseekContinueDelayMs) without any
DEVTOOLS-only override. -/
structure ServerConfigOut where
  serverConfig : ServerConfigDto
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_ServerConfig_Out := "extension/server_config/out.ts"

def serverConfigOutNamed : TsNamedCodec ServerConfigOut :=
  named relFile_ApiTypes_Extension_ServerConfig_Out "ServerConfigOut" <|
    object "ServerConfigOut" <|
      withTagField "command" "server_config" <|
        ServerConfigOut.mk
          <$> (·.serverConfig) ~: prop "serverConfig" serverConfigDtoNamed.codec

def decls : List TsDecl := [serverConfigOutNamed.decl]

end ApiTypes.Extension.ServerConfig
