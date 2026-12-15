import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.KnownCodeLanguages.FromToFence
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.Lexer

open ParseIt
open ParseIt.Char
open LeanServerParserModel
open LeanServerParserModel.ParseItExtra
open LeanServerParserModel.KnownCodeLanguages

def parseTagAttrsStr (raw : String) : List TagAttr :=
  (splitWs (trimStr raw)).map fun tok =>
    match tok.splitOn "=" with
    | [k, v] => { key? := some (toLowerAscii k), value := stripOuterQuotes v }
    | k :: rest =>
      if rest.isEmpty then { key? := none, value := stripOuterQuotes k }
      else { key? := some (toLowerAscii k), value := stripOuterQuotes ("=".intercalate rest) }
    | [] => { key? := none, value := "" }

def findTagAttr (attrs : List TagAttr) (keys : List String) : Option String :=
  attrs.findSome? fun a =>
    match a.key? with
    | some k => if keys.contains k then some a.value else none
    | none => none

def findBareTagAttr (attrs : List TagAttr) : Option String :=
  attrs.findSome? fun a => if a.key?.isNone then some a.value else none

def parseFenceInfo (tickCount : Nat) (rawInfo : String) : FenceInfo :=
  let toks := splitWs (trimStr rawInfo)
  match toks with
  | [] => { tickCount, rawInfo, langToken? := none, knownLang? := none, attrs := [] }
  | first :: rest =>
    if first.contains '=' then
      { tickCount, rawInfo, langToken? := none, knownLang? := none, attrs := parseTagAttrsStr rawInfo }
    else
      let lang := toLowerAscii first
      { tickCount
        rawInfo
        langToken? := some lang
        knownLang? := KnownCodeLang.fromFenceTag? lang
        attrs := parseTagAttrsStr (" ".intercalate rest) }

def pTagAttrsUntilGt : CharP (List TagAttr) := do
  let raw ← takeWhileChar (· != '>')
  discard <| char '>'
  return parseTagAttrsStr raw

end LeanServerParserModel.Lexer
