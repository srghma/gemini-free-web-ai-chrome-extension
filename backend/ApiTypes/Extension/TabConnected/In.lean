module

public import TsJsonCodecExtra
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types

@[expose] public section

namespace ApiTypes.Extension.TabConnected

open TsJsonCodecExtra
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote

structure TabConnectedIn where
  tabId : String
  provider : Option String := none
  title : String := "Chat Tab"
  turns : Array ExtractedTurn := #[]
  promptText : String := ""
  buttonLabel : String := "Run"
  preferenceVote : Option PreferenceVoteData := none
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_TabConnected_In := "extension/tab_connected/in.ts"

def tabConnectedInNamed : TsNamedCodec TabConnectedIn :=
  named relFile_ApiTypes_Extension_TabConnected_In "TabConnectedIn" <|
    object "TabConnectedIn" <|
      withTagField "event" "tab_connected" <|
        TabConnectedIn.mk
          <$> (·.tabId) ~: prop "tabId" string
          <*> (·.provider) ~: propOptional "provider" string
          <*> (·.title) ~: propDefault "title" "Chat Tab" string
          <*> (·.turns) ~: propDefault "turns" #[] (array extractedTurnNamed.codec)
          <*> (·.promptText) ~: propDefault "promptText" "" string
          <*> (·.buttonLabel) ~: propDefault "buttonLabel" "Run" string
          <*> (·.preferenceVote) ~: propOptionalNull "preferenceVote" preferenceVoteDataNamed.codec

def decls : List TsDecl := [tabConnectedInNamed.decl]

end ApiTypes.Extension.TabConnected
