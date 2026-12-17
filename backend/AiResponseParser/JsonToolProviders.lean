import Lean.Data.Json
import NonEmpty.StringSlice.Basic
import Codec
import JsonCodec
import JsonCodecExtra.PathCodec
import NonEmptyExtra
import AiResponseParser.Types
import LenientJsonParser

namespace AiResponseParser

open Lean
open NonEmpty.StringSlice
open JsonCodec
open NonEmptyExtra
open LenientJsonParser

private def toJsonPath (p : JsonCodec.Path) : JsonPath :=
  p.filterMap fun
    | .key k => (NonEmptyStringSlice.fromSlice? k.toSlice).map JsonPathSegment.key
    | .index i => some (.index i)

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

private def rawItemToCall (allowMissingName : Bool) (path : JsonCodec.Path) (raw : RawToolItem) :
    Option ExtractedToolCall :=
  let typeSkip := match raw.type? with
    | some t => nonToolBlockTypes.contains t.toLower
    | none => false
  if typeSkip then none
  else
    let name? := raw.name? <|> (raw.fn?.bind (·.name?))
    let argsJson := (raw.args? <|> (raw.fn?.bind (·.args?))).getD (Json.mkObj [])
    let jsonPath := toJsonPath path
    match name? with
    | some name => some { name, args := argsJson, basePath := jsonPath }
    | none =>
      if allowMissingName then
        some { name := "".toSlice, args := argsJson, basePath := jsonPath }
      else none

private def toolItemCodec (allowMissingName : Bool := false) : PathJsonCodec ExtractedToolCall where
  decode j := fun path => do
    let raw ← rawToolItemCodec.decode j
    match rawItemToCall allowMissingName path raw with
    | some call => .ok call
    | none => .error (.named "ToolCallItem" .missingValue)
  encode call :=
    (extractedToolCallCodec.encodeRaw call, call)

private def singleToolItemCodec (allowMissingName : Bool := false) :
    PathJsonCodec (List ExtractedToolCall) :=
  Codec.dimap
    (fun xs => xs.headD { name := "".toSlice, args := Json.mkObj [] })
    (fun c => [c])
    (toolItemCodec allowMissingName)

def callFromItem (path : JsonPath) (item : Json) (allowMissingName : Bool := false) :
    Option ExtractedToolCall :=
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

private def namedContainerKeys : List String := [
  "tool_calls", "tool_call", "function_call", "functionCall",
  "calls", "output", "content", "parts"
]

private def callsFromDataCodec : Nat → PathJsonCodec (List ExtractedToolCall)
  | 0 =>
    { decode := fun j _ => .error (.named "MaxProviderDepth" (.unexpectedValue j))
      encode := fun xs => (.null, xs) }
  | rem' + 1 =>
    let recCalls := callsFromDataCodec rem'
    let recObjCalls := recCalls <~< PathJsonCodec.lift JsonCodec.jobject
    let itemOrNested (allowMissingName : Bool) : PathJsonCodec (List ExtractedToolCall) :=
      PathJsonCodec.orElseLazy
        (singleToolItemCodec allowMissingName)
        (fun _ => recCalls)
    let openAiChoice : PathJsonCodec (List ExtractedToolCall) :=
      PathJsonCodec.firstOf [
        fun _ => PathJsonCodec.atKey "message" recCalls,
        fun _ => PathJsonCodec.atKey "delta" recCalls,
        fun _ => recCalls
      ]
    let geminiCandidate : PathJsonCodec (List ExtractedToolCall) :=
      PathJsonCodec.orElseLazy
        (PathJsonCodec.atKey "content" recCalls)
        (fun _ => recCalls)
    let objEnvelope : PathJsonCodec (List ExtractedToolCall) :=
      PathJsonCodec.firstOf [
        fun _ => PathJsonCodec.atKey "choices" (PathJsonCodec.collectArray openAiChoice),
        fun _ => PathJsonCodec.atKey "candidates" (PathJsonCodec.collectArray geminiCandidate),
        fun _ => PathJsonCodec.atFirstKeyTagged namedContainerKeys fun k =>
          let isExplicitTc := k == "tool_calls" || k == "tool_call" || k == "calls"
          PathJsonCodec.orElseLazy
            (PathJsonCodec.collectArray (itemOrNested isExplicitTc))
            (fun _ => recObjCalls),
        fun _ => PathJsonCodec.atKey "message" recObjCalls,
        fun _ => singleToolItemCodec false
      ]
    PathJsonCodec.orElseLazy
      (PathJsonCodec.collectArray (itemOrNested true))
      (fun _ => objEnvelope <~< PathJsonCodec.lift JsonCodec.jobject)

def callsFromData (data : Json) : Option (List ExtractedToolCall) :=
  (PathJsonCodec.run (callsFromDataCodec 7) data).toOption

private def emptyToolCallsJsonCodec : JsonCodec.JsonCodec Bool :=
  JsonCodec.firstOf [
    fun _ => Codec.dimap (fun _ => #[]) Array.isEmpty JsonCodec.jarray,
    fun _ => JsonCodec.object "EmptyToolCallsEnvelope" <|
      (fun a? b? c? d? =>
        [a?, b?, c?, d?].any fun
          | some arr => arr.isEmpty
          | none => false)
        <$> (fun _ => none) ~ JsonCodec.propOptionalTry "tool_calls" JsonCodec.jarray
        <*> (fun _ => none) ~ JsonCodec.propOptionalTry "tool_call" JsonCodec.jarray
        <*> (fun _ => none) ~ JsonCodec.propOptionalTry "calls" JsonCodec.jarray
        <*> (fun _ => none) ~ JsonCodec.propOptionalTry "function_calls" JsonCodec.jarray
  ]

def isEmptyToolCallJson (raw : String) : Bool :=
  match parseJsonLenient raw with
  | some j => (emptyToolCallsJsonCodec.decode j).toOption.getD false
  | none => false

def coerceCalls (raw : String) : Option (List ExtractedToolCall) :=
  let trimmed := raw.trimAscii.toString
  if trimmed.isEmpty then none
  else
    let blocks := jsonBlocks trimmed
    let candidates := trimmed :: (blocks.filter (· != trimmed))
    candidates.findSome? (fun cand => parseJsonLenient cand >>= callsFromData)

end AiResponseParser
