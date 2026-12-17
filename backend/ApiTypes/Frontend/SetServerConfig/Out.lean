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

private def relFile := "frontend/set_server_config/out.ts"

def setServerConfigOutNamed : TsNamedCodec SetServerConfigOut :=
  named relFile "SetServerConfigOut" <|
    object "SetServerConfigOut" <|
      SetServerConfigOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.serverConfig) ~: prop "serverConfig" serverConfigDtoNamed.codec

def outDecls : List TsDecl := [setServerConfigOutNamed.decl]

end ApiTypes.Frontend.SetServerConfig
