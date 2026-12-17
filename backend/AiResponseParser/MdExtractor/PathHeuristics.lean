module

-- ==== FILE: backend/AiResponseParser/MdExtractor/PathHeuristics.lean ====
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser

@[inline, implicit_reducible] private def isCleanTrimChar (c : Char) : Bool :=
  c.isWhitespace || (c matches '`' | '*' | ':' | '#')

@[inline] def cleanTokenSlice (raw : String.Slice) : String.Slice :=
  (raw.dropWhile isCleanTrimChar).dropEndWhile isCleanTrimChar

@[inline, implicit_reducible] private def isValidPathEnd (c : Char) : Bool :=
  c.isAlphanum || (c matches '_' | '-' | '[' | ']')

def isLooksLikePathSlice (candidate : String.Slice) : Bool :=
  if candidate.isEmpty then false
  else if candidate.any Char.isWhitespace then false
  else if candidate == ".".toSlice || candidate == "..".toSlice then false
  else if !(candidate.contains '.' || candidate.contains '/') then false
  else if startsWithCI candidate "http://".toSlice || startsWithCI candidate "https://".toSlice then false
  else
    match candidate.back? with
    | some last => isValidPathEnd last
    | none => false

@[inline] def isLooksLikePath (candidate : String) : Bool :=
  isLooksLikePathSlice candidate.toSlice

def findBacktickedSlice (line : String.Slice) : Option String.Slice := Id.run do
  let mut skipOffset : Nat := 0
  for ⟨p, hp⟩ in line.positions do
    if p.offset.byteIdx >= skipOffset && p.get hp == '`' then
      let pNext := p.next hp
      let afterOpen := line.sliceFrom pNext
      let inner := afterOpen.takeWhile (· != '`')
      let rest := afterOpen.dropWhile (· != '`')
      if rest.startsWith "`" then
        if !inner.isEmpty then
          return some inner
        skipOffset := pNext.offset.byteIdx + 1
      else
        return none
  return none

def stripNumberPrefixSlice (s : String.Slice) : String.Slice :=
  let afterDigits := s.dropWhile Char.isDigit
  if afterDigits.utf8ByteSize == s.utf8ByteSize then s
  else
    match afterDigits.front? with
    | some '.' | some ')' =>
      let afterPunct := afterDigits.drop 1
      match afterPunct.front? with
      | some c => if c.isWhitespace then afterPunct.dropWhile Char.isWhitespace else s
      | none => s
    | _ => s

@[inline] def stripTrailingColonsSlice (s : String.Slice) : String.Slice :=
  s.dropEndWhile (· == ':')

def stripBoldWrapperSlice (s : String.Slice) : String.Slice :=
  match s.dropPrefix? "**" with
  | some r =>
    match r.dropSuffix? "**" with
    | some inner => inner.trimAscii
    | none => s
  | none => s

def stripBacktickWrapperSlice (s : String.Slice) : String.Slice :=
  match s.dropPrefix? "`" with
  | some r =>
    match r.dropSuffix? "`" with
    | some inner => if !inner.contains '`' then inner.trimAscii else s
    | none => s
  | none => s

end AiResponseParser
