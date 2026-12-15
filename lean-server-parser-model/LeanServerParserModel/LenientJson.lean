import Lean.Data.Json
import ParseIt
import LeanServerParserModel.ParseItExtra

namespace LeanServerParserModel

open Lean
open ParseIt
open ParseIt.Char
open LeanServerParserModel.ParseItExtra

private def isDigitChar (c : Char) : Bool :=
  '0' <= c && c <= '9'

private def hexDigitVal? (c : Char) : Option Nat :=
  if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
  else if 'a' <= c && c <= 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' <= c && c <= 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def jsonHexDigit : CharP Nat := do
  let c ← anyToken
  match hexDigitVal? c with
  | some v => return v
  | none => throwUnexpected (some c)

private def jsonStringCore : CharP String := do
  discard <| char '"'
  let mut acc := ""
  repeat do
    let ch ← anyToken
    if ch == '"' then
      return acc
    else if ch == '\\' then
      let esc ← anyToken
      if esc == 'u' then
        let d1 ← jsonHexDigit
        let d2 ← jsonHexDigit
        let d3 ← jsonHexDigit
        let d4 ← jsonHexDigit
        acc := acc.push (Char.ofNat (d1 * 4096 + d2 * 256 + d3 * 16 + d4))
      else
        let mapped := match esc with
          | '"' => '"'
          | '\\' => '\\'
          | '/' => '/'
          | 'b' => '\x08'
          | 'f' => '\x0c'
          | 'n' => '\n'
          | 'r' => '\r'
          | 't' => '\t'
          | other => other
        acc := acc.push mapped
    else
      acc := acc.push ch
  throwUnexpected

private def jsonNumberCore : CharP Json := do
  let (_, sl) ← captureSlice do
    optional (char '-')
    let c ← tokenFilter isDigitChar
    if c != '0' then
      discard <| dropMany (tokenFilter isDigitChar)
    optional do
      discard <| char '.'
      discard <| takeMany1 (tokenFilter isDigitChar)
    optional do
      discard <| tokenFilter (fun ch => ch == 'e' || ch == 'E')
      optional (tokenFilter (fun ch => ch == '+' || ch == '-'))
      discard <| takeMany1 (tokenFilter isDigitChar)
  match Json.parse sl.copy with
  | .ok j => return j
  | .error _ => throwUnexpected

private def jsonLiteralCore : CharP Json :=
  first [
    string "true" *> pure (Json.bool true),
    string "false" *> pure (Json.bool false),
    string "null" *> pure Json.null
  ]

mutual
private partial def jsonValueCore (inArray : Bool) : CharP Json := do
  ws
  match ← peekChar? with
  | none => throwUnexpected
  | some ch =>
    if ch == '{' then jsonObjectCore inArray
    else if ch == '[' then jsonArrayCore
    else if ch == '"' then Json.str <$> jsonStringCore
    else if ch == '-' || isDigitChar ch then jsonNumberCore
    else jsonLiteralCore

private partial def jsonObjectCore (inArray : Bool) : CharP Json := do
  discard <| char '{'
  ws
  match ← peekChar? with
  | none => return Json.mkObj []
  | some '}' =>
    discard <| anyToken
    return Json.mkObj []
  | some ']' =>
    if inArray then return Json.mkObj []
    else throwUnexpected (some ']')
  | some _ =>
    let mut pairs : Array (String × Json) := (#[]).markLinear
    repeat do
      ws
      match ← peekChar? with
      | none => return Json.mkObj pairs.toList
      | some '}' =>
        discard <| anyToken
        return Json.mkObj pairs.toList
      | some ']' =>
        if inArray then return Json.mkObj pairs.toList
        else throwUnexpected (some ']')
      | some _ =>
        let key ← jsonStringCore
        ws
        discard <| char ':'
        ws
        let val ← jsonValueCore false
        pairs := pairs.push (key, val)
        ws
        match ← peekChar? with
        | none => return Json.mkObj pairs.toList
        | some '}' =>
          discard <| anyToken
          return Json.mkObj pairs.toList
        | some ']' =>
          if inArray then return Json.mkObj pairs.toList
          else throwUnexpected (some ']')
        | some ',' =>
          let nextAfterComma ← lookAhead (anyToken *> ws *> peekChar?)
          match nextAfterComma with
          | some nxt =>
            if inArray && (nxt == '{' || nxt == '[' || nxt == ']') then
              return Json.mkObj pairs.toList
            else
              discard <| anyToken
              ws
              if nxt == '}' then
                discard <| anyToken
                return Json.mkObj pairs.toList
              else
                pure ()
          | none =>
            discard <| anyToken
            return Json.mkObj pairs.toList
        | some other => throwUnexpected (some other)
    return Json.mkObj pairs.toList

private partial def jsonArrayCore : CharP Json := do
  discard <| char '['
  ws
  match ← peekChar? with
  | none => return Json.arr #[]
  | some ']' =>
    discard <| anyToken
    return Json.arr #[]
  | some _ =>
    let mut items : Array Json := (#[]).markLinear
    repeat do
      ws
      match ← peekChar? with
      | none => return Json.arr items
      | some ']' =>
        discard <| anyToken
        return Json.arr items
      | some _ =>
        let item ← jsonValueCore true
        items := items.push item
        ws
        match ← peekChar? with
        | none => return Json.arr items
        | some ']' =>
          discard <| anyToken
          return Json.arr items
        | some ',' =>
          discard <| anyToken
          ws
          match ← peekChar? with
          | none => return Json.arr items
          | some ']' =>
            discard <| anyToken
            return Json.arr items
          | some _ => pure ()
        | some other => throwUnexpected (some other)
    return Json.arr items
end

def parseJsonSafe (raw : String) : Option Json :=
  match Json.parse raw with
  | .ok j => some j
  | .error _ => none

private def lenientTopParser (startsWithBrace : Bool) : CharP Json := do
  let firstVal ← jsonValueCore startsWithBrace
  ws
  if ← atEof then
    return firstVal
  else
    let mut items : Array Json := (#[firstVal]).markLinear
    while (← peekChar?) == some ',' do
      discard <| anyToken
      ws
      if ← atEof then
        return Json.arr items
      let v ← jsonValueCore true
      items := items.push v
      ws
    endOfInput
    return Json.arr items

def parseJsonLenient (raw : String) : Option Json :=
  match parseJsonSafe raw with
  | some j => some j
  | none =>
    let trimmed := raw.trimAscii.toString
    if trimmed.isEmpty then none
    else
      let startsWithBrace := trimmed.startsWith "{"
      match Parser.parseString (lenientTopParser startsWithBrace) trimmed with
      | .ok j => some j
      | .error _ => none

structure JsonSpan where
  startByte : Nat
  stopByte : Nat
  text : String
  deriving Repr, BEq

def jsonBlockSpans (text : String) : List JsonSpan :=
  let sl := text.toSlice
  let stepSpan : CharP (Option JsonSpan) := do
    let c ← lookAhead anyToken
    if c == '{' || c == '[' then
      match ← option? (withSpan (captureSlice (balancedBracketP true))) with
      | some ((_, cap), st, en) =>
        return some { startByte := st.byteIdx, stopByte := en.byteIdx, text := cap.copy }
      | none =>
        discard <| anyToken
        return none
    else
      discard <| anyToken
      return none
  let collect : CharP (Array JsonSpan) :=
    foldl (fun acc opt => match opt with | some sp => acc.push sp | none => acc) (#[]).markLinear stepSpan
  match Parser.parseSlice collect sl with
  | .ok arr => arr.toList
  | .error _ => []

def jsonBlocks (text : String) : List String :=
  (jsonBlockSpans text).map (·.text)

end LeanServerParserModel
