import TsJsonCodecExtra

namespace ApiTypes.Frontend.RunTurnCommands

open TsJsonCodecExtra

private def relFile := "frontend/run_turn_commands/in.ts"

structure SelectedBlockInput where
  blockId : Option String := none
  lang : String
  code : String
  deriving Repr, BEq, Inhabited

structure RunTurnCommandsIn where
  tabId : String
  turnId : String
  selectedBlocks : Option (Array SelectedBlockInput) := none
  deriving Repr, BEq, Inhabited

def selectedBlockInputNamed : TsNamedCodec SelectedBlockInput :=
  named relFile "SelectedBlockInput" <|
    object "SelectedBlockInput" <|
      SelectedBlockInput.mk
        <$> (·.blockId) ~: propOptional "blockId" string
        <*> (·.lang) ~: prop "lang" string
        <*> (·.code) ~: prop "code" string

def runTurnCommandsInNamed : TsNamedCodec RunTurnCommandsIn :=
  named relFile "RunTurnCommandsIn" <|
    object "RunTurnCommandsIn" <|
      RunTurnCommandsIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.turnId) ~: prop "turnId" string
        <*> (·.selectedBlocks) ~: propOptional "selectedBlocks" (array selectedBlockInputNamed.codec)

def inDecls : List TsDecl := [selectedBlockInputNamed.decl, runTurnCommandsInNamed.decl]

end ApiTypes.Frontend.RunTurnCommands
