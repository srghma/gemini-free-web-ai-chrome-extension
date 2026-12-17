module

-- ==== FILE: backend/AiResponseParser/StringUtils/Search.lean ====
public import AiResponseParser.StringUtils.CharIs
public import AiResponseParser.StringUtils.Case

@[expose] public section

namespace AiResponseParser

@[inline] def findSubstrPos? (hay needle : String.Slice) : Option hay.Pos :=
  if needle.isEmpty then some hay.startPos
  else hay.find? needle

@[inline] def findSubstr? (hay needle : String.Slice) : Option Nat :=
  (findSubstrPos? hay needle).map (·.offset.byteIdx)

def findSubstrCIPos? (hay needle : String.Slice) : Option hay.Pos := Id.run do
  if needle.isEmpty then
    return some hay.startPos
  for ⟨p, _⟩ in hay.positions do
    if (matchPrefixCI? hay p needle).isSome then
      return some p
  return none

@[inline] def findSubstrCI? (hay needle : String.Slice) : Option Nat :=
  (findSubstrCIPos? hay needle).map (·.offset.byteIdx)

@[inline] def containsSubstr (hay needle : String.Slice) : Bool :=
  needle.isEmpty || hay.contains needle

@[inline] def containsSubstrCI (hay needle : String.Slice) : Bool :=
  (findSubstrCIPos? hay needle).isSome

def containsWord (hay word : String.Slice) : Bool := Id.run do
  if word.isEmpty then
    return false
  let mut prevWord := false
  for ⟨p, hp⟩ in hay.positions do
    if !prevWord then
      let rest := hay.sliceFrom p
      if let some after := rest.dropPrefix? word then
        match after.front? with
        | none => return true
        | some c => if !isWordChar c then return true
    prevWord := isWordChar (p.get hp)
  return false

end AiResponseParser
