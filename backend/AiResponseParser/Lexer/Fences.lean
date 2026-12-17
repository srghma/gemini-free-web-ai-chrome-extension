module

-- ==== FILE: backend/AiResponseParser/Lexer/Fences.lean ====
public import ParseIt
public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.Lexer.Attrs
public import AiResponseParser.KnownCodeLanguages.LexSpec
public import AiResponseParser.MultilineCodeBlocks

@[expose] public section

namespace AiResponseParser.Lexer

open ParseIt
open ParseIt.Char
open AiResponseParser
open AiResponseParser.ParseItExtra
open AiResponseParser.KnownCodeLanguages

def pBacktickRun3 : CharP Nat := do
  discard <| string "```"
  let mut n : Nat := 3
  while (← peekChar?) == some '`' do
    discard <| anyToken
    n := n + 1
  return n

private partial def scanInlineSameLineFence : CharP Unit := do
  while true do
    match ← peekChar? with
    | none | some '\n' => throwUnexpected
    | some '`' =>
      if (← option? (lookAhead pBacktickRun3)).isSome then
        return ()
      else
        discard <| anyToken
    | some _ =>
      discard <| anyToken

private def pInlineSameLineFence : CharP (String.Slice × Bool) := do
  let (_, sl) ← captureSlice scanInlineSameLineFence
  discard <| pBacktickRun3
  return (sl, true)

def pFenceCore : CharP (FenceInfo × String.Slice × Bool) := do
  let tickCount ← pBacktickRun3
  match ← option? pInlineSameLineFence with
  | some (inlineBody, closed) =>
    let info : FenceInfo := { tickCount, rawInfo := "".toSlice, langToken? := none, knownLang? := none, attrsRaw := "".toSlice }
    return (info, inlineBody, closed)
  | none =>
    let rawInfo ← takeLineSlice
    let info := parseFenceInfo tickCount rawInfo
    match ← peekChar? with
    | none => return (info, "".toSlice, false)
    | some '\n' =>
      discard <| anyToken
      let spec := (info.knownLang?.map KnownCodeLang.lexSpec).getD {}
      let (body, closed) ← parseFenceBodyWithSpec spec
      return (info, body, closed)
    | some _ => throwUnexpected

def pFenceTok : CharP ResponseToken := do
  let ((info, body, closed), raw, st, en) ← withSpanSliceCap pFenceCore
  return .fence info body closed raw { startByte := st, stopByte := en }

end AiResponseParser.Lexer
