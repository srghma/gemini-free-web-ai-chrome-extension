module

public import TsJsonCodecExtra
public import ApiTypes.Frontend.GetState.Out

@[expose] public section

namespace ApiTypes.Frontend.SetServerConfig

open TsJsonCodecExtra
open ApiTypes.Frontend.GetState

structure SetServerConfigOut where
  ok : Bool
  serverConfig : ServerConfigDto
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Frontend_SetServerConfig_Out := "frontend/set_server_config/out.ts"

def setServerConfigOutNamed : TsNamedCodec SetServerConfigOut :=
  named relFile_ApiTypes_Frontend_SetServerConfig_Out "SetServerConfigOut" <|
    object "SetServerConfigOut" <|
      SetServerConfigOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.serverConfig) ~: prop "serverConfig" serverConfigDtoNamed.codec

def outDecls : List TsDecl := [setServerConfigOutNamed.decl]

end ApiTypes.Frontend.SetServerConfig
