module

public import TsJsonCodecExtra
public import AiResponseParser.ValidMinutesDuration.JsonCodec

@[expose] public section

namespace ApiTypes.Frontend.SetChatTimeout

open TsJsonCodecExtra
open AiResponseParser

def validMinutesDurationTsCodec : TsJsonCodec ValidMinutesDuration :=
  { codec := validMinutesDurationCodec, ts := .ref "common/valid_minutes_duration.ts" "ValidMinutesDuration" }

structure SetChatTimeoutIn where
  tabId : String
  timeout : ValidMinutesDuration
  inheritServerDefault : Bool := false
  deriving Repr, BEq

def relFile_ApiTypes_Frontend_SetChatTimeout_In := "frontend/set_chat_timeout/in.ts"

def setChatTimeoutInNamed : TsNamedCodec SetChatTimeoutIn :=
  named relFile_ApiTypes_Frontend_SetChatTimeout_In "SetChatTimeoutIn" <|
    object "SetChatTimeoutIn" <|
      SetChatTimeoutIn.mk
        <$> (·.tabId) ~: prop "tabId" string
        <*> (·.timeout) ~: prop "timeout" validMinutesDurationTsCodec
        <*> (·.inheritServerDefault) ~: propDefaultReq "inheritServerDefault" false boolean

def inDecls : List TsDecl := [setChatTimeoutInNamed.decl]

end ApiTypes.Frontend.SetChatTimeout
