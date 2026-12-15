import Lean.Data.Json
import ParseIt

namespace LeanServerParserModel

open Lean
open ParseIt
open ParseIt.Char

abbrev JParser (α : Type) := Parser (Error.Basic CharIterator) CharIterator Char α

instance {α : Type} : Inhabited (JParser α) := ⟨throwUnexpected⟩

private def isJsonWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r'

def jsonWs : JParser Unit :=
  discard <| dropMany (tokenFilter isJsonWs)

private def isDigitChar (c : Char) : Bool :=
  '0' <= c && c <= '9'

private def hexDigitVal? (c : Char) : Option Nat :=
  if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
  else if 'a' <= c && c <= 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' <= c && c <= 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def jsonHexDigit : JParser Nat := do
  let c ← anyToken
  match hexDigitVal? c with
  | some v => return v
  | none => throwUnexpected (some c)

private def jsonStringCore : JParser String := do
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

private def jsonNumberCore : JParser Json := do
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

private def jsonLiteralCore : JParser Json :=
  first [
    string "true" *> pure (Json.bool true),
    string "false" *> pure (Json.bool false),
    string "null" *> pure Json.null
  ]

private def peekChar : JParser (Option Char) :=
  option? (lookAhead anyToken)

private def atEof : JParser Bool := do
  return (← peekChar).isNone

mutual
private partial def jsonValueCore (inArray : Bool) : JParser Json := do
  jsonWs
  match ← peekChar with
  | none => throwUnexpected
  | some ch =>
    if ch == '{' then jsonObjectCore inArray
    else if ch == '[' then jsonArrayCore
    else if ch == '"' then Json.str <$> jsonStringCore
    else if ch == '-' || isDigitChar ch then jsonNumberCore
    else jsonLiteralCore

private partial def jsonObjectCore (inArray : Bool) : JParser Json := do
  discard <| char '{'
  jsonWs
  match ← peekChar with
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
      jsonWs
      match ← peekChar with
      | none => return Json.mkObj pairs.toList
      | some '}' =>
        discard <| anyToken
        return Json.mkObj pairs.toList
      | some ']' =>
        if inArray then return Json.mkObj pairs.toList
        else throwUnexpected (some ']')
      | some _ =>
        let key ← jsonStringCore
        jsonWs
        discard <| char ':'
        jsonWs
        let val ← jsonValueCore false
        pairs := pairs.push (key, val)
        jsonWs
        match ← peekChar with
        | none => return Json.mkObj pairs.toList
        | some '}' =>
          discard <| anyToken
          return Json.mkObj pairs.toList
        | some ']' =>
          if inArray then return Json.mkObj pairs.toList
          else throwUnexpected (some ']')
        | some ',' =>
          let nextAfterComma ← lookAhead (anyToken *> jsonWs *> peekChar)
          match nextAfterComma with
          | some nxt =>
            if inArray && (nxt == '{' || nxt == '[' || nxt == ']') then
              return Json.mkObj pairs.toList
            else
              discard <| anyToken
              jsonWs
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

private partial def jsonArrayCore : JParser Json := do
  discard <| char '['
  jsonWs
  match ← peekChar with
  | none => return Json.arr #[]
  | some ']' =>
    discard <| anyToken
    return Json.arr #[]
  | some _ =>
    let mut items : Array Json := (#[]).markLinear
    repeat do
      jsonWs
      match ← peekChar with
      | none => return Json.arr items
      | some ']' =>
        discard <| anyToken
        return Json.arr items
      | some _ =>
        let item ← jsonValueCore true
        items := items.push item
        jsonWs
        match ← peekChar with
        | none => return Json.arr items
        | some ']' =>
          discard <| anyToken
          return Json.arr items
        | some ',' =>
          discard <| anyToken
          jsonWs
          match ← peekChar with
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

private def lenientTopParser (startsWithBrace : Bool) : JParser Json := do
  let firstVal ← jsonValueCore startsWithBrace
  jsonWs
  if ← atEof then
    return firstVal
  else
    let mut items : Array Json := (#[firstVal]).markLinear
    while (← peekChar) == some ',' do
      discard <| anyToken
      jsonWs
      if ← atEof then
        return Json.arr items
      let v ← jsonValueCore true
      items := items.push v
      jsonWs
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

-- ============================================================
-- Balanced JSON span scanner via ParseIt
-- ============================================================

structure JsonSpan where
  startByte : Nat
  stopByte : Nat
  text : String
  deriving Repr, BEq

private def balancedBracketP : JParser Unit := do
  let opener ← tokenFilter (fun c => c == '{' || c == '[' || c == '(')
  let closer := match opener with
    | '{' => '}'
    | '[' => ']'
    | _ => ')'
  let mut depth : Nat := 1
  let mut quote : Option Char := none
  let mut escaped := false
  while depth > 0 do
    let ch ← anyToken
    match quote with
    | some q =>
      if escaped then escaped := false
      else if ch == '\\' then escaped := true
      else if ch == q then quote := none
    | none =>
      if ch == '"' || ch == '\'' then
        quote := some ch
      else if ch == opener then
        depth := depth + 1
      else if ch == closer then
        depth := depth - 1

/-- Match a balanced `{...}`, `[...]`, or `(...)` starting at `slice` start, returning stop byte offset relative to `slice`'s underlying string. -/
def matchBracketFromSlice (sl : String.Slice) : Option Nat :=
  match Parser.parseSlice (withSpan balancedBracketP) sl with
  | .ok (_, _, stopPos) => some stopPos.byteIdx
  | .error _ => none

def jsonBlockSpans (text : String) : List JsonSpan :=
  let sl := text.toSlice
  let stepSpan : JParser (Option JsonSpan) := do
    let c ← lookAhead anyToken
    if c == '{' || c == '[' then
      match ← option? (withSpan (captureSlice balancedBracketP)) with
      | some ((_, cap), st, en) =>
        return some { startByte := st.byteIdx, stopByte := en.byteIdx, text := cap.copy }
      | none =>
        discard <| anyToken
        return none
    else
      discard <| anyToken
      return none
  let collect : JParser (Array JsonSpan) :=
    foldl (fun acc opt => match opt with | some sp => acc.push sp | none => acc) (#[]).markLinear stepSpan
  match Parser.parseSlice collect sl with
  | .ok arr => arr.toList
  | .error _ => []

def jsonBlocks (text : String) : List String :=
  (jsonBlockSpans text).map (·.text)

def firstJson (text : String) : Option Json :=
  (jsonBlockSpans text).findSome? (fun span => parseJsonSafe span.text)


def matchBracketArr (arr : Array Char) (start : Nat) : Option Nat :=
  if h0 : start < arr.size then
    let opener := arr[start]
    let closer? : Option Char :=
      if opener == '{' then some '}'
      else if opener == '[' then some ']'
      else if opener == '(' then some ')'
      else none
    match closer? with
    | none => none
    | some closer =>
      let rec go (i fuel depth : Nat) (quote : Option Char) (escaped : Bool) : Option Nat :=
        match fuel with
        | 0 => none
        | fuel' + 1 =>
          if hi : i < arr.size then
            let ch := arr[i]
            match quote with
            | some q =>
              if escaped then go (i + 1) fuel' depth (some q) false
              else if ch == '\\' then go (i + 1) fuel' depth (some q) true
              else if ch == q then go (i + 1) fuel' depth none false
              else go (i + 1) fuel' depth (some q) false
            | none =>
              if ch == '"' || ch == '\'' then
                go (i + 1) fuel' depth (some ch) false
              else if ch == opener then
                go (i + 1) fuel' (depth + 1) none false
              else if ch == closer then
                let depth' := depth - 1
                if depth' == 0 then some i
                else go (i + 1) fuel' depth' none false
              else go (i + 1) fuel' depth none false
          else none
      go start (arr.size - start + 1) 0 none false
  else none

end LeanServerParserModel
