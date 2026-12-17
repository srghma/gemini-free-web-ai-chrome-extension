module

-- ==== FILE: backend/AiResponseParser/Types/ToFromStringCommon.lean ====
public import AiResponseParser.Types
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser

open KnownCodeLanguages

def emptyInputStr : String := "empty_input"
def unknownLangStr : String := "unknown"
def toolCallsLangStr : String := "tool_calls"

def defaultPipeIndent : Nat := 2
def toolPipeIndent : Nat := 4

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
