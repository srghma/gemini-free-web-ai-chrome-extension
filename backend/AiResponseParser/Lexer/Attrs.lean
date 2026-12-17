module

-- ==== FILE: backend/AiResponseParser/Lexer/Attrs.lean ====
public import ParseIt
public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.KnownCodeLanguages.Types
public import AiResponseParser.KnownCodeLanguages.FromFence
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.Lexer

open ParseIt
open ParseIt.Char
open AiResponseParser
open AiResponseParser.ParseItExtra
open AiResponseParser.KnownCodeLanguages

@[inline] def parseTagAttrsSlice (raw : String.Slice) :=
  (splitWsIter raw).map fun tok =>
    let k := tok.takeWhile (· != '=')
    match (tok.dropWhile (· != '=')).dropPrefix? "=" with
    | some v => ({ key? := some k, value := stripOuterQuotes v } : TagAttr)
    | none   => ({ key? := none, value := stripOuterQuotes tok } : TagAttr)

@[inline] def FenceInfo.attrs (fi : FenceInfo) :=
  parseTagAttrsSlice fi.attrsRaw

@[inline] def XmlToolParam.attrs (p : XmlToolParam) :=
  parseTagAttrsSlice p.attrsRaw

def findTagAttr {C : Type} [ForIn Id C TagAttr] (attrs : C) (keys : List String) : Option String.Slice := Id.run do
  for a in attrs do
    if let some k := a.key? then
      if keys.any (fun key => k.eqIgnoreAsciiCase key.toSlice) then
        return some a.value
  return none

def findBareTagAttr {C : Type} [ForIn Id C TagAttr] (attrs : C) : Option String.Slice := Id.run do
  for a in attrs do
    if a.key?.isNone then
      return some a.value
  return none

def parseFenceInfo (tickCount : Nat) (rawInfo : String.Slice) : FenceInfo :=
  let trimmed := rawInfo.trimAscii
  if trimmed.isEmpty then
    { tickCount, rawInfo, langToken? := none, knownLang? := none, attrsRaw := "".toSlice }
  else
    let first := trimmed.takeWhile (fun (c : Char) => !c.isWhitespace)
    let rest := trimmed.dropWhile (fun (c : Char) => !c.isWhitespace)
    if first.contains '=' then
      { tickCount, rawInfo, langToken? := none, knownLang? := none, attrsRaw := trimmed }
    else
      { tickCount
        rawInfo
        langToken? := some first
        knownLang? := KnownCodeLang.fromFenceTag? first.copy
        attrsRaw := rest }

def pTagAttrsUntilGt : CharP String.Slice := do
  let raw ← takeWhileCharSlice (· != '>')
  discard <| char '>'
  return raw

end AiResponseParser.Lexer
