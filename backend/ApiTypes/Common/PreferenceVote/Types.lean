module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Common.PreferenceVote

open TsJsonCodecExtra

inductive PreferenceSide where
  | left
  | right
  deriving Repr, BEq, Inhabited

structure PreferenceOption where
  index : Nat
  side : PreferenceSide
  text : String
  deriving Repr, BEq, Inhabited

structure PreferenceVoteData where
  question : String
  options : Array PreferenceOption
  hasSubmitButton : Bool
  isSubmitDisabled : Bool
  deriving Repr, BEq, Inhabited

def relFile_ApiTypes_Common_PreferenceVote_Types := "common/preference_vote/types.ts"

def preferenceSideNamed : TsNamedCodec PreferenceSide :=
  named relFile_ApiTypes_Common_PreferenceVote_Types "PreferenceSide" <|
    tsEnumCodec PreferenceSide
      | .left => "left"
      | .right => "right"

def preferenceOptionNamed : TsNamedCodec PreferenceOption :=
  named relFile_ApiTypes_Common_PreferenceVote_Types "PreferenceOption" <|
    object "PreferenceOption" <|
      PreferenceOption.mk
        <$> (·.index) ~: prop "index" nat
        <*> (·.side) ~: prop "side" preferenceSideNamed.codec
        <*> (·.text) ~: prop "text" string

def preferenceVoteDataNamed : TsNamedCodec PreferenceVoteData :=
  named relFile_ApiTypes_Common_PreferenceVote_Types "PreferenceVoteData" <|
    object "PreferenceVoteData" <|
      PreferenceVoteData.mk
        <$> (·.question) ~: prop "question" string
        <*> (·.options) ~: prop "options" (array preferenceOptionNamed.codec)
        <*> (·.hasSubmitButton) ~: prop "hasSubmitButton" boolean
        <*> (·.isSubmitDisabled) ~: prop "isSubmitDisabled" boolean

def decls : List TsDecl := [
  preferenceSideNamed.decl,
  preferenceOptionNamed.decl,
  preferenceVoteDataNamed.decl
]

end ApiTypes.Common.PreferenceVote
