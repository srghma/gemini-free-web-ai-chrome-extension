module

public import AiResponseParser.Types
public import AiResponseParser.KnownCodeLanguages.FromFence
public import AiResponseParser.Types.ToFromStringCommon

@[expose] public section

namespace AiResponseParser

open KnownCodeLanguages

def MaybeLang.ofSlice (raw : String.Slice) : MaybeLang :=
  match KnownCodeLang.fromFenceTag? raw with
  | some lang => .known lang
  | none =>
    match raw with
    | "" => .unknownOrEmpty ""
    | "tool_calls" | "toolcalls" => .unknownOrEmpty toolCallsLangStr
    | other => .unknownOrEmpty other

end AiResponseParser
