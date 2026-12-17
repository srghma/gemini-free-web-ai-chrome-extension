module

public import TsJsonCodecExtra
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Common.PreferenceVote.Types

@[expose] public section

namespace ApiTypes.Extension.TabChatUpdate

open TsJsonCodecExtra
open ApiTypes.Common.Turn
open ApiTypes.Common.PreferenceVote

structure TabChatUpdateIn where
  tabId : String
  provider : Option String := none
  title : Option String := none
  isPrinting : Option Bool := none
  isNetworkStreaming : Option Bool := none
  buttonLabel : Option String := none
  promptText : Option String := none
  turns : Option (Array ExtractedTurn) := none
  /-- Absent (`none`) = leave existing vote; explicit `null` (`some none`) = clear; `some (some v)` = set. -/
  preferenceVote : Option (Option PreferenceVoteData) := none
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Extension_TabChatUpdate_In := "extension/tab_chat_update/in.ts"

def tabChatUpdateInNamed : TsNamedCodec TabChatUpdateIn :=
  named relFile_ApiTypes_Extension_TabChatUpdate_In "TabChatUpdateIn" <|
    object "TabChatUpdateIn" <|
      withTagField "event" "tab_chat_update" <|
        TabChatUpdateIn.mk
          <$> (·.tabId) ~: prop "tabId" string
          <*> (·.provider) ~: propOptional "provider" string
          <*> (·.title) ~: propOptional "title" string
          <*> (·.isPrinting) ~: propOptional "isPrinting" boolean
          <*> (·.isNetworkStreaming) ~: propOptional "isNetworkStreaming" boolean
          <*> (·.buttonLabel) ~: propOptional "buttonLabel" string
          <*> (·.promptText) ~: propOptional "promptText" string
          <*> (·.turns) ~: propOptional "turns" (array extractedTurnNamed.codec)
          <*> (·.preferenceVote) ~: propOptionalTri "preferenceVote" preferenceVoteDataNamed.codec

def decls : List TsDecl := [tabChatUpdateInNamed.decl]

end ApiTypes.Extension.TabChatUpdate
