import AiResponseParser.Types
import AiResponseParser.KnownCodeLanguages.FromFence
import AiResponseParser.Types.ToFromStringCommon

namespace AiResponseParser

open KnownCodeLanguages

def MaybeLang.ofSlice (raw : String) : MaybeLang :=
  match KnownCodeLang.fromFenceTag? raw with
  | some lang => .known lang
  | none =>
    match normalizeLangTag raw with
    | "" => .unknownOrEmpty ""
    | "tool_calls" | "toolcalls" => .unknownOrEmpty toolCallsLangStr
    | other => .unknownOrEmpty other

end AiResponseParser
