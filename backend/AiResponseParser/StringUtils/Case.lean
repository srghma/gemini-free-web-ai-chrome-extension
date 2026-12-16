-- ==== FILE: backend/AiResponseParser/StringUtils/Case.lean ====
namespace AiResponseParser

def toLowerAscii (s : String.Slice) : String :=
  if s.any Char.isUpper then
    s.foldl (fun acc c => acc.push c.toLower) ""
  else
    s.copy

@[inline] def eqIgnoreCase (a b : String.Slice) : Bool :=
  a.eqIgnoreAsciiCase b

def matchPrefixCI? (s : String.Slice) (startPos : s.Pos) (pfx : String.Slice) : Option s.Pos := Id.run do
  let mut sp := startPos
  for pc in pfx.chars do
    if h : sp ≠ s.endPos then
      if (sp.get h).toLower != pc.toLower then
        return none
      sp := sp.next h
    else
      return none
  return some sp

@[inline] def startsWithCI (s pfx : String.Slice) : Bool :=
  (matchPrefixCI? s s.startPos pfx).isSome

@[inline] def stripPrefixCI? (s pfx : String.Slice) : Option String.Slice :=
  (matchPrefixCI? s s.startPos pfx).map s.sliceFrom

def matchSuffixCI? (s sfx : String.Slice) : Option s.Pos := Id.run do
  let mut sp := s.endPos
  for sc in sfx.revChars do
    match sp.prev? with
    | none => return none
    | some prevPos =>
      if h : prevPos ≠ s.endPos then
        if (prevPos.get h).toLower != sc.toLower then
          return none
        sp := prevPos
      else
        return none
  return some sp

@[inline] def endsWithCI (s sfx : String.Slice) : Bool :=
  (matchSuffixCI? s sfx).isSome

@[inline] def stripSuffixCI? (s sfx : String.Slice) : Option String.Slice :=
  (matchSuffixCI? s sfx).map s.sliceTo

end AiResponseParser
