module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.RunTurnCommands

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_RunTurnCommands_Out := "frontend/run_turn_commands/out.ts"

structure RunTurnCommandsOut where
  ok : Bool
  error : Option String := none
  deriving Repr, BEq, Inhabited

def runTurnCommandsOutNamed : TsNamedCodec RunTurnCommandsOut :=
  named relFile_ApiTypes_Frontend_RunTurnCommands_Out "RunTurnCommandsOut" <|
    object "RunTurnCommandsOut" <|
      RunTurnCommandsOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.error) ~: propOptional "error" string

def outDecls : List TsDecl := [runTurnCommandsOutNamed.decl]

end ApiTypes.Frontend.RunTurnCommands
