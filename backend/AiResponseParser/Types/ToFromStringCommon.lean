-- ==== FILE: backend/AiResponseParser/Types/ToFromStringCommon.lean ====
import AiResponseParser.Types
import AiResponseParser.StringUtils

namespace AiResponseParser

open KnownCodeLanguages

def emptyInputStr : String := "empty_input"
def unknownLangStr : String := "unknown"
def toolCallsLangStr : String := "tool_calls"

def defaultPipeIndent : Nat := 2
def toolPipeIndent : Nat := 4

abbrev normalizeLangTag (raw : String.Slice) : String :=
  toLowerAscii raw.trimAscii

@[inline] def isDefaultPlainLang : MaybeLang → Bool
  | .unknownOrEmpty "" => true
  | .known (.nonExecutable .text) => true
  | .unknownOrEmpty "text" => true
  | _ => false

@[inline] def splitLinesPreserveEmpty (text : String.Slice) :=
  -- same as `(text.replace "\r\n" "\n").split "\n"`
  (text.split '\n').map (fun (l : String.Slice) => if l.endsWith "\r" then l.dropEnd 1 else l)

abbrev joinLines : List String -> String := String.intercalate "\n"

end AiResponseParser
