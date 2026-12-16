import Lean.Data.Json
import NonEmpty.StringSlice.Basic
import Codec
import JsonCodec
import NonEmptyExtra
import AiResponseParser.Types
import AiResponseParser.LenientJson

namespace AiResponseParser

open Lean
open NonEmpty.StringSlice
open JsonCodec
open NonEmptyExtra

private def mkKeySeg (k : String.Slice) : Option JsonPathSegment :=
  (NonEmptyStringSlice.fromSlice? k).map JsonPathSegment.key

private def pushKey (p : JsonPath) (k : String.Slice) : JsonPath :=
  match mkKeySeg k with
  | some seg => p ++ [seg]
  | none => p

def getField? (j : Json) (k : String) : Option Json :=
  match j with
  | .obj m => m.get? k
  | _ => none

def getArr? (j : Json) : Option (Array Json) :=
  match j with
  | .arr a => some a
  | _ => none

def getNonEmptyStr? (j : Json) : Option String :=
  match j with
  | .str s => if s.isEmpty then none else some s
  | _ => none

def getBool? (j : Json) : Option Bool :=
  match j with
  | .bool b => some b
  | _ => none

def isJsonObj (j : Json) : Bool :=
  match j with
  | .obj _ => true
  | _ => false

def isJsonArr (j : Json) : Bool :=
  match j with
  | .arr _ => true
  | _ => false

def firstSomeOpt {α : Type} : List (Option α) → Option α
  | [] => none
  | some x :: _ => some x
  | none :: rest => firstSomeOpt rest

private def nonToolBlockTypes : List String := [
  "text", "thinking", "reasoning", "redacted_thinking", "tool_result", "output_text", "input_text"
]

private def resolveArgsJson (raw : Json) : Json :=
  match raw with
  | .str s =>
    match parseJsonLenient s with
    | some parsed => parsed
    | none => .str s
  | other => other

def argsJsonCodec : JsonCodec.JsonCodec Json :=
  Codec.codec' (fun j => .ok (resolveArgsJson j)) id

/-- Canonical bidirectional codec for `{ "name": ..., "arguments": ... }`. -/
def extractedToolCallCodec : JsonCodec.JsonCodec ExtractedToolCall :=
  JsonCodec.object "ExtractedToolCall" <|
    (fun name args => { name, args, basePath := [] })
      <$> (·.name) ~ JsonCodec.prop "name" nonEmptyStrSliceCodec
      <*> (·.args) ~ JsonCodec.propDefault "arguments" (Json.mkObj []) argsJsonCodec

private structure RawFnPayload where
  name? : Option String.Slice
  args? : Option Json

private def rawFnPayloadCodec : JsonCodec.JsonCodec RawFnPayload :=
  JsonCodec.object "FunctionPayload" <|
    RawFnPayload.mk
      <$> (·.name?) ~ JsonCodec.propOptionalTry "name" nonEmptyStrSliceCodec
      <*> (·.args?) ~ JsonCodec.propOptionalFirst ["arguments", "args", "input"] argsJsonCodec

private structure RawToolItem where
  type? : Option String
  fn? : Option RawFnPayload
  name? : Option String.Slice
  args? : Option Json

private def rawToolItemCodec : JsonCodec.JsonCodec RawToolItem :=
  JsonCodec.object "ToolCallItem" <|
    RawToolItem.mk
      <$> (·.type?) ~ JsonCodec.propOptionalTry "type" JsonCodec.string
      <*> (·.fn?)   ~ JsonCodec.propOptionalFirst ["function", "function_call", "functionCall"] rawFnPayloadCodec
      <*> (·.name?) ~ JsonCodec.propOptionalFirst ["name", "tool", "tool_name", "recipient_name"] nonEmptyStrSliceCodec
      <*> (·.args?) ~ JsonCodec.propOptionalFirst ["arguments", "parameters", "args", "input"] argsJsonCodec

def callFromItem (path : JsonPath) (item : Json) (allowMissingName : Bool := false) : Option ExtractedToolCall :=
  match rawToolItemCodec.decode item with
  | .error _ => none
  | .ok raw =>
    let typeSkip := match raw.type? with
      | some t => nonToolBlockTypes.contains t.toLower
      | none => false
    if typeSkip then none
    else
      let name? := raw.name? <|> (raw.fn?.bind (·.name?))
      let argsJson := (raw.args? <|> (raw.fn?.bind (·.args?))).getD (Json.mkObj [])
      match name? with
      | some name => some { name, args := argsJson, basePath := path }
      | none =>
        if allowMissingName then
          some { name := "".toSlice, args := argsJson, basePath := path }
        else none

mutual
private def collectFromArray (basePath : JsonPath) (items : List Json) (remDepth : Nat) (allowMissingName : Bool := false) : Option (List ExtractedToolCall) :=
  match remDepth with
  | 0 => none
  | rem' + 1 =>
    let (_, calls) := items.foldl (fun (acc : Nat × Array ExtractedToolCall) item =>
      let (idx, cs) := acc
      let itemPath := basePath ++ [.index idx]
      let cs' :=
        match callFromItem itemPath item allowMissingName with
        | some c => cs.push c
        | none =>
          if isJsonObj item || isJsonArr item then
            match callsFromDataRem itemPath item rem' with
            | some nested => nested.foldl Array.push cs
            | none => cs
          else cs
      (idx + 1, cs')
    ) (0, (#[]).markLinear)
    if calls.isEmpty then none else some calls.toList

private def callsFromDataRem (basePath : JsonPath) (data : Json) (remDepth : Nat) : Option (List ExtractedToolCall) :=
  match remDepth with
  | 0 => none
  | rem' + 1 =>
    match data with
    | .arr arr => collectFromArray basePath arr.toList rem' true
    | .obj _ =>
      let choicesCalls :=
        match getField? data "choices" >>= getArr? with
        | some arr =>
          let (_, cs) := arr.toList.foldl (fun (acc : Nat × Array ExtractedToolCall) c =>
            let (idx, out) := acc
            let cPath : JsonPath := (pushKey basePath "choices".toSlice) ++ [JsonPathSegment.index idx]
            let out' :=
              if isJsonObj c then
                let (mPath, m) :=
                  match getField? c "message" with
                  | some msg => (pushKey cPath "message".toSlice, msg)
                  | none =>
                    match getField? c "delta" with
                    | some d => (pushKey cPath "delta".toSlice, d)
                    | none => (cPath, c)
                match callsFromDataRem mPath m rem' with
                | some nested => nested.foldl Array.push out
                | none => out
              else out
            (idx + 1, out')
          ) (0, (#[]).markLinear)
          if cs.isEmpty then none else some cs.toList
        | none => none
      match choicesCalls with
      | some cs => some cs
      | none =>
        let candCalls :=
          match getField? data "candidates" >>= getArr? with
          | some arr =>
            let (_, cs) := arr.toList.foldl (fun (acc : Nat × Array ExtractedToolCall) c =>
              let (idx, out) := acc
              let cPath : JsonPath := (pushKey basePath "candidates".toSlice) ++ [JsonPathSegment.index idx]
              let out' :=
                if isJsonObj c then
                  let (mPath, m) :=
                    match getField? c "content" with
                    | some ct => (pushKey cPath "content".toSlice, ct)
                    | none => (cPath, c)
                  match callsFromDataRem mPath m rem' with
                  | some nested => nested.foldl Array.push out
                  | none => out
                else out
              (idx + 1, out')
            ) (0, (#[]).markLinear)
            if cs.isEmpty then none else some cs.toList
          | none => none
        match candCalls with
        | some cs => some cs
        | none =>
          let namedContainers : List (String × Option Json) := [
            ("tool_calls", getField? data "tool_calls"),
            ("tool_call", getField? data "tool_call"),
            ("function_call", getField? data "function_call"),
            ("functionCall", getField? data "functionCall"),
            ("calls", getField? data "calls"),
            ("output", getField? data "output"),
            ("content", getField? data "content"),
            ("parts", getField? data "parts")
          ]
          let containerCalls := namedContainers.findSome? fun (k, v?) =>
            match (v? : Option Json) with
            | some (.arr arr) =>
              let isExplicitTc := k == "tool_calls" || k == "tool_call" || k == "calls"
              collectFromArray (pushKey basePath k.toSlice) arr.toList rem' isExplicitTc
            | some c => if isJsonObj c then callsFromDataRem (pushKey basePath k.toSlice) c rem' else none
            | none => none
          match containerCalls with
          | some cs => some cs
          | none =>
            let msgCalls :=
              match getField? data "message" with
              | some m => if isJsonObj m then callsFromDataRem (pushKey basePath "message".toSlice) m rem' else none
              | none => none
            match msgCalls with
            | some cs => some cs
            | none =>
              match callFromItem basePath data false with
              | some c => some [c]
              | none => none
    | _ => none
end

def callsFromData (data : Json) : Option (List ExtractedToolCall) :=
  callsFromDataRem [] data 7

def isEmptyToolCallJson (raw : String) : Bool :=
  match parseJsonLenient raw with
  | some (.arr arr) => arr.isEmpty
  | some j@(.obj _) =>
    ["tool_calls", "tool_call", "calls", "function_calls"].any fun k =>
      match getField? j k with
      | some (.arr arr) => arr.isEmpty
      | _ => false
  | _ => false

def coerceCalls (raw : String) : Option (List ExtractedToolCall) :=
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then none
  else
    let blocks := jsonBlocks trimmed
    let candidates := trimmed :: (blocks.filter (· != trimmed))
    candidates.findSome? (fun cand => parseJsonLenient cand >>= callsFromData)

end AiResponseParser
