import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.Lexer.Attrs
import LeanServerParserModel.KnownCodeLanguages.LexSpec
import LeanServerParserModel.MultilineCodeBlocks

namespace LeanServerParserModel.Lexer

open ParseIt
open ParseIt.Char
open LeanServerParserModel
open LeanServerParserModel.ParseItExtra
open LeanServerParserModel.KnownCodeLanguages

def pBacktickRun3 : CharP Nat := do
  discard <| string "```"
  let mut n : Nat := 3
  while (← peekChar?) == some '`' do
    discard <| anyToken
    n := n + 1
  return n

private def pInlineSameLineFence : CharP (String × Bool) := do
  let mut acc := ""
  while true do
    match ← peekChar? with
    | none | some '\n' => throwUnexpected
    | some '`' =>
      if (← option? pBacktickRun3).isSome then
        return (acc, true)
      else
        discard <| anyToken
        acc := acc.push '`'
    | some c =>
      discard <| anyToken
      acc := acc.push c
  throwUnexpected

def pFenceCore : CharP (FenceInfo × String × Bool) := do
  let tickCount ← pBacktickRun3
  match ← option? pInlineSameLineFence with
  | some (inlineBody, closed) =>
    let info : FenceInfo := { tickCount, rawInfo := "", langToken? := none, knownLang? := none, attrs := [] }
    return (info, inlineBody, closed)
  | none =>
    let rawInfo ← takeLine
    let info := parseFenceInfo tickCount rawInfo
    match ← peekChar? with
    | none => return (info, "", false)
    | some '\n' =>
      discard <| anyToken
      let spec := (info.knownLang?.map KnownCodeLang.lexSpec).getD {}
      let (body, closed) ← parseFenceBodyWithSpec spec
      return (info, body, closed)
    | some _ => throwUnexpected

def pFenceTok : CharP ResponseToken := do
  let ((info, body, closed), raw, st, en) ← withSpanCap pFenceCore
  return .fence info body closed raw { startByte := st, stopByte := en }

end LeanServerParserModel.Lexer
