module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.RunTurnCommands

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_RunTurnCommands_In := "frontend/run_turn_commands/in.ts"

structure SelectedBlockInput where
  blockId : String
  deriving Repr, BEq, Inhabited

structure RunTurnCommandsIn where
  tabId : String
  turnId : String
  selectedBlocks : Option (Array SelectedBlockInput) := none
  deriving Repr, BEq, Inhabited

def selectedBlockInputNamed : TsNamedCodec SelectedBlockInput :=
  named relFile_ApiTypes_Frontend_RunTurnCommands_In "SelectedBlockInput" <|
    object "SelectedBlockInput" <|
      SelectedBlockInput.mk
        <$> (·.blockId) ~: prop "blockId" string

def runTurnCommandsInNamed : TsNamedCodec RunTurnCommandsIn :=
  named relFile_ApiTypes_Frontend_RunTurnCommands_In "RunTurnCommandsIn" <|
    object "RunTurnCommandsIn" <|
      RunTurnCommandsIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string
        <*> (·.selectedBlocks) ~: propOptional "selectedBlocks" (array selectedBlockInputNamed.codec)

def inDecls : List TsDecl := [selectedBlockInputNamed.decl, runTurnCommandsInNamed.decl]

end ApiTypes.Frontend.RunTurnCommands
