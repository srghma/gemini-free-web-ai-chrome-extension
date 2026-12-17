module

public import Lean.Data.Json
public import Lean.Data.Json.Parser
public import Std.Internal.Parsec

@[expose] public section

namespace LenientJsonParser

open Lean
open Std.Internal.Parsec
open Std.Internal.Parsec.String

private partial def strCoreLenient (acc : String) : Parser String := do
  let c ← any
  if c == '"' then
    return acc
  else if c == '\\' then
    let esc ← attempt Lean.Json.Parser.escapedChar <|> any
    strCoreLenient (acc.push esc)
  else
    strCoreLenient (acc.push c)

@[inline] private def strLenient : Parser String := do
  skipChar '"'
  strCoreLenient ""

@[inline] private def literalCore : Parser Json :=
  (skipString "true" *> pure (Json.bool true))
  <|> (skipString "false" *> pure (Json.bool false))
  <|> (skipString "null" *> pure Json.null)

@[inline] private def peekAfterComma : Parser (Option Char) := fun it =>
  match (skip *> ws *> peek?) it with
  | .success _ c? => .success it c?
  | .error _ _ => .success it none

mutual
  private partial def arrayCore (depth : Nat) (acc : Array Json) : Parser (Array Json) := do
    ws
    match ← peek? with
    | none => return acc
    | some ']' =>
      skip
      ws
      return acc
    | some _ =>
      let item ← anyCore depth true
      let acc' := acc.push item
      ws
      match ← peek? with
      | none => return acc'
      | some ']' =>
        skip
        ws
        return acc'
      | some ',' =>
        skip
        ws
        arrayCore depth acc'
      | some c => fail s!"unexpected character '{c}' in array"

  private partial def objectCore (depth : Nat) (inArray : Bool)
      (kvs : Std.TreeMap.Raw String Json) : Parser (Std.TreeMap.Raw String Json) := do
    ws
    match ← peek? with
    | none => return kvs
    | some '}' =>
      skip
      ws
      return kvs
    | some ']' =>
      if inArray then return kvs
      else fail "unexpected ']' in object"
    | some _ =>
      let k ← strLenient
      ws
      skipChar ':'
      ws
      let v ← anyCore depth false
      let kvs' := kvs.insert k v
      ws
      match ← peek? with
      | none => return kvs'
      | some '}' =>
        skip
        ws
        return kvs'
      | some ']' =>
        if inArray then return kvs'
        else fail "unexpected ']' in object"
      | some ',' =>
        match ← peekAfterComma with
        | none =>
          skip
          ws
          return kvs'
        | some nxt =>
          if inArray && (nxt == '{' || nxt == '[' || nxt == ']') then
            return kvs'
          else
            skip
            ws
            if nxt == '}' then
              skip
              ws
              return kvs'
            else
              objectCore depth inArray kvs'
      | some c => fail s!"unexpected character '{c}' in object"

  private partial def anyCore (depth : Nat) (inArray : Bool) : Parser Json := do
    ws
    match ← peek? with
    | none => fail "unexpected end of input"
    | some c =>
      if (c == '[' || c == '{') && depth == 0 then
        fail s!"nesting deeper than {Lean.Json.Parser.maxDepth} levels"
      else if c == '[' then
        skip
        let arr ← arrayCore (depth - 1) (Array.mkEmpty 4)
        return Json.arr arr
      else if c == '{' then
        skip
        let kvs ← objectCore (depth - 1) inArray ∅
        return Json.obj kvs
      else if c == '"' then
        let s ← strLenient
        ws
        return Json.str s
      else if c == '-' || ('0' <= c && c <= '9') then
        let n ← Lean.Json.Parser.num
        ws
        return Json.num n
      else
        let v ← literalCore
        ws
        return v
end

private def lenientTopParser (startsWithBrace : Bool) : Parser Json := do
  let firstVal ← anyCore Lean.Json.Parser.maxDepth startsWithBrace
  ws
  if ← isEof then
    return firstVal
  else
    let mut items : Array Json := (#[firstVal]).markLinear
    while (← peek?) == some ',' do
      skip
      ws
      if ← isEof then
        return Json.arr items
      let v ← anyCore Lean.Json.Parser.maxDepth true
      items := items.push v
      ws
    eof
    return Json.arr items

@[inline] def parseJsonSafe (raw : String) : Option Json :=
  (Lean.Json.parse raw).toOption

def parseJsonLenient (raw : String) : Option Json :=
  match parseJsonSafe raw with
  | some j => some j
  | none =>
    let trimmed := raw.trimAscii.copy
    if trimmed.isEmpty then none
    else
      let startsWithBrace := trimmed.startsWith "{"
      (Parser.run (lenientTopParser startsWithBrace) trimmed).toOption

end LenientJsonParser
