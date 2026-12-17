module

-- ==== FILE: backend/AiResponseParser/StringUtils/TrimSplit.lean ====
public import AiResponseParser.StringUtils.CharIs

@[expose] public section

namespace AiResponseParser

@[inline] def normalizeNewlines (s : String.Slice) : String :=
  if s.contains "\r\n" then s.replace "\r\n" "\n" else s.copy

@[inline] def trimSpacesOnly (s : String.Slice) : String.Slice :=
  (s.dropWhile isSpaceOrTab).dropEndWhile isSpaceOrTab

@[inline] def splitWsIter (s : String.Slice) :=
  Std.Iter.filter (fun (x : String.Slice) => !x.isEmpty) (s.split Char.isWhitespace)

@[inline] private def hasAtLeastTwoChars (s : String.Slice) : Bool :=
  if h : s.startPos ≠ s.endPos then
    s.startPos.next h ≠ s.endPos
  else
    false

def stripOuterQuotes (s : String.Slice) : String.Slice :=
  let t := s.trimAscii
  if hasAtLeastTwoChars t then
    match t.front?, t.back? with
    | some '"', some '"'
    | some '\'', some '\'' =>
      ((t.drop 1).dropEnd 1).trimAscii
    | _, _ => t
  else t

def stripMatchingQuotesOrBackticks (s : String.Slice) : String.Slice :=
  if hasAtLeastTwoChars s then
    match s.front?, s.back? with
    | some '"', some '"'
    | some '\'', some '\''
    | some '`', some '`' =>
      (s.drop 1).dropEnd 1
    | _, _ => s
  else s

end AiResponseParser
