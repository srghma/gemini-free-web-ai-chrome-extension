import Lean.Data.Json
import LeanServerParserModel.Types
import LeanServerParserModel.LexerTypes
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open Lean
open NonEmpty.String

private def mkKeySeg (k : String) : Option JsonPathSegment :=
  (NonEmptyString.fromString? k).map JsonPathSegment.key

private def pushKey (p : JsonPath) (k : String) : JsonPath :=
  match mkKeySeg k with
  | some seg => p ++ [seg]
  | none => p

def getField? (j : Json) (k : String) : Option Json :=
  match j with
  | .obj m => (m.get? k)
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

def parseJsonSafe (raw : String) : Option Json :=
  match Json.parse raw with
  | .ok j => some j
  | .error _ => none

private def skipWsArr (arr : Array Char) (pos : Nat) : Nat :=
  let rec go (i fuel : Nat) : Nat :=
    match fuel with
    | 0 => i
    | fuel' + 1 =>
      if h : i < arr.size then
        let c := arr[i]
        if c == ' ' || c == '\t' || c == '\n' || c == '\r' then go (i + 1) fuel'
        else i
      else i
  go pos (arr.size - pos + 1)

private def hexDigitVal? (c : Char) : Option Nat :=
  if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
  else if 'a' <= c && c <= 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' <= c && c <= 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def parseJsonStringArr (arr : Array Char) (pos : Nat) : Option (String × Nat) :=
  if h0 : pos < arr.size then
    if arr[pos] != '"' then none
    else
      let rec go (i fuel : Nat) (acc : List Char) : Option (String × Nat) :=
        match fuel with
        | 0 => none
        | fuel' + 1 =>
          if hi : i < arr.size then
            let ch := arr[i]
            if ch == '"' then some (String.ofList acc.reverse, i + 1)
            else if ch == '\\' then
              if hi1 : i + 1 < arr.size then
                let esc := arr[i + 1]
                if esc == 'u' then
                  if hi5 : i + 5 < arr.size then
                    match hexDigitVal? arr[i+2], hexDigitVal? arr[i+3], hexDigitVal? arr[i+4], hexDigitVal? arr[i+5] with
                    | some d1, some d2, some d3, some d4 =>
                      let code := d1 * 4096 + d2 * 256 + d3 * 16 + d4
                      go (i + 6) fuel' (Char.ofNat code :: acc)
                    | _, _, _, _ => none
                  else none
                else
                  let mapped :=
                    if esc == '"' then '"'
                    else if esc == '\\' then '\\'
                    else if esc == '/' then '/'
                    else if esc == 'b' then '\x08'
                    else if esc == 'f' then '\x0c'
                    else if esc == 'n' then '\n'
                    else if esc == 'r' then '\r'
                    else if esc == 't' then '\t'
                    else esc
                  go (i + 2) fuel' (mapped :: acc)
              else none
            else go (i + 1) fuel' (ch :: acc)
          else none
      go (pos + 1) (arr.size - pos + 1) []
  else none

private def parseJsonNumberArr (arr : Array Char) (pos : Nat) : Option (Json × Nat) :=
  let n := arr.size
  let i0 := pos
  let i1 := if h : i0 < n then if arr[i0] == '-' then i0 + 1 else i0 else i0
  let rec takeDigits (i fuel : Nat) : Nat :=
    match fuel with
    | 0 => i
    | fuel' + 1 =>
      if h : i < n then
        if isAsciiDigit arr[i] then takeDigits (i + 1) fuel' else i
      else i
  if h1 : i1 < n then
    let c1 := arr[i1]
    if !isAsciiDigit c1 then none
    else
      let i2 :=
        if c1 == '0' then i1 + 1
        else takeDigits (i1 + 1) (n - i1 + 1)
      let i3 :=
        if h2 : i2 < n then
          if arr[i2] == '.' then
            let afterDot := takeDigits (i2 + 1) (n - i2 + 1)
            if afterDot > i2 + 1 then afterDot else i2
          else i2
        else i2
      let i4 :=
        if h3 : i3 < n then
          if arr[i3] == 'e' || arr[i3] == 'E' then
            let j1 := if hj : i3 + 1 < n then
              if arr[i3 + 1] == '+' || arr[i3 + 1] == '-' then i3 + 2 else i3 + 1
              else i3 + 1
            let j2 := takeDigits j1 (n - j1 + 1)
            if j2 > j1 then j2 else i3
          else i3
        else i3
      let rawNum := sliceChars arr pos i4
      match Json.parse rawNum with
      | .ok j => some (j, i4)
      | .error _ => none
  else none

private def parseJsonLiteralArr (arr : Array Char) (pos : Nat) : Option (Json × Nat) :=
  let s4 := sliceChars arr pos (pos + 4)
  let s5 := sliceChars arr pos (pos + 5)
  if s4 == "true" then some (Json.bool true, pos + 4)
  else if s5 == "false" then some (Json.bool false, pos + 5)
  else if s4 == "null" then some (Json.null, pos + 4)
  else none

mutual
private def parseJsonValueArr (arr : Array Char) (pos : Nat) (inArray : Bool) (fuel : Nat) : Option (Json × Nat) :=
  match fuel with
  | 0 => none
  | fuel' + 1 =>
    let cur := skipWsArr arr pos
    if h : cur < arr.size then
      let ch := arr[cur]
      if ch == '{' then parseJsonObjectArr arr cur inArray fuel'
      else if ch == '[' then parseJsonArrayArr arr cur fuel'
      else if ch == '"' then
        match parseJsonStringArr arr cur with
        | some (s, nxt) => some (Json.str s, nxt)
        | none => none
      else if ch == '-' || isAsciiDigit ch then parseJsonNumberArr arr cur
      else parseJsonLiteralArr arr cur
    else none

termination_by fuel

private def parseJsonObjLoop (arr : Array Char) (inArray : Bool) (cur : Nat) (pairs : List (String × Json)) (fuel : Nat) : Option (Json × Nat) :=
  match fuel with
  | 0 => none
  | fuel' + 1 =>
    if hc : cur < arr.size then
      match parseJsonStringArr arr cur with
      | none => none
      | some (key, afterKey) =>
        let c1 := skipWsArr arr afterKey
        if hc1 : c1 < arr.size then
          if arr[c1] != ':' then none
          else
            let c2 := skipWsArr arr (c1 + 1)
            match parseJsonValueArr arr c2 false fuel' with
            | none => none
            | some (val, afterVal) =>
              let pairs' := pairs ++ [(key, val)]
              let c3 := skipWsArr arr afterVal
              if hc3 : c3 < arr.size then
                let ch := arr[c3]
                if ch == '}' then some (Json.mkObj pairs', c3 + 1)
                else if inArray && ch == ']' then some (Json.mkObj pairs', c3)
                else if ch == ',' then
                  let afterComma := skipWsArr arr (c3 + 1)
                  if ha : afterComma < arr.size then
                    let nxt := arr[afterComma]
                    if nxt == '}' then some (Json.mkObj pairs', afterComma + 1)
                    else if inArray && (nxt == '{' || nxt == '[' || nxt == ']') then
                      some (Json.mkObj pairs', c3)
                    else parseJsonObjLoop arr inArray afterComma pairs' fuel'
                  else some (Json.mkObj pairs', afterComma)
                else none
              else some (Json.mkObj pairs', c3)
        else none
    else some (Json.mkObj pairs, cur)

termination_by fuel

private def parseJsonObjectArr (arr : Array Char) (pos : Nat) (inArray : Bool) (fuel : Nat) : Option (Json × Nat) :=
  match fuel with
  | 0 => none
  | fuel' + 1 =>
    if h0 : pos < arr.size then
      if arr[pos] != '{' then none
      else
        let cur0 := skipWsArr arr (pos + 1)
        if h1 : cur0 < arr.size then
          if arr[cur0] == '}' then some (Json.mkObj [], cur0 + 1)
          else if inArray && arr[cur0] == ']' then some (Json.mkObj [], cur0)
          else parseJsonObjLoop arr inArray cur0 [] fuel'
        else some (Json.mkObj [], cur0)
    else none

termination_by fuel

private def parseJsonArrLoop (arr : Array Char) (cur : Nat) (items : List Json) (fuel : Nat) : Option (Json × Nat) :=
  match fuel with
  | 0 => none
  | fuel' + 1 =>
    match parseJsonValueArr arr cur true fuel' with
    | none => none
    | some (item, afterItem) =>
      let items' := items ++ [item]
      let c1 := skipWsArr arr afterItem
      if hc1 : c1 < arr.size then
        let ch := arr[c1]
        if ch == ']' then some (Json.arr items'.toArray, c1 + 1)
        else if ch == ',' then
          let c2 := skipWsArr arr (c1 + 1)
          if hc2 : c2 < arr.size then
            if arr[c2] == ']' then some (Json.arr items'.toArray, c2 + 1)
            else parseJsonArrLoop arr c2 items' fuel'
          else some (Json.arr items'.toArray, c2)
        else none
      else some (Json.arr items'.toArray, c1)

termination_by fuel

private def parseJsonArrayArr (arr : Array Char) (pos : Nat) (fuel : Nat) : Option (Json × Nat) :=
  match fuel with
  | 0 => none
  | fuel' + 1 =>
    if h0 : pos < arr.size then
      if arr[pos] != '[' then none
      else
        let cur0 := skipWsArr arr (pos + 1)
        if h1 : cur0 < arr.size then
          if arr[cur0] == ']' then some (Json.arr #[], cur0 + 1)
          else parseJsonArrLoop arr cur0 [] fuel'
        else some (Json.arr #[], cur0)
    else none
termination_by fuel
end

def parseJsonLenient (raw : String) : Option Json :=
  match parseJsonSafe raw with
  | some j => some j
  | none =>
    let trimmed := trimStr raw
    if trimmed.isEmpty then none
    else
      let arr := trimmed.toList.toArray
      let fuel := arr.size * 2 + 10
      let startsWithBrace := if h : 0 < arr.size then arr[0] == '{' else false
      match parseJsonValueArr arr 0 startsWithBrace fuel with
      | none => none
      | some (firstVal, nextPos) =>
        let cur := skipWsArr arr nextPos
        if cur == arr.size then some firstVal
        else if h : cur < arr.size then
          if arr[cur] == ',' then
            let rec loop (c : Nat) (loopFuel : Nat) (items : List Json) : Option Json :=
              match loopFuel with
              | 0 => none
              | loopFuel' + 1 =>
                if hc : c < arr.size then
                  if arr[c] == ',' then
                    let c1 := skipWsArr arr (c + 1)
                    if c1 == arr.size then some (Json.arr items.toArray)
                    else
                      match parseJsonValueArr arr c1 true fuel with
                      | none => none
                      | some (v, nxt) =>
                        let c2 := skipWsArr arr nxt
                        loop c2 loopFuel' (items ++ [v])
                  else none
                else some (Json.arr items.toArray)
            loop cur fuel [firstVal]
          else none
        else none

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

structure JsonSpan where
  start : Nat
  stop : Nat
  text : String
  deriving Repr, BEq

def jsonBlockSpans (text : String) : List JsonSpan :=
  let arr := text.toList.toArray
  let rec go (i fuel : Nat) (acc : List JsonSpan) : List JsonSpan :=
    match fuel with
    | 0 => acc.reverse
    | fuel' + 1 =>
      if hi : i < arr.size then
        let ch := arr[i]
        if ch == '{' || ch == '[' then
          match matchBracketArr arr i with
          | some endIdx =>
            let span : JsonSpan := { start := i, stop := endIdx + 1, text := sliceChars arr i (endIdx + 1) }
            go (endIdx + 1) fuel' (span :: acc)
          | none => go (i + 1) fuel' acc
        else go (i + 1) fuel' acc
      else acc.reverse
  go 0 (arr.size + 1) []

def jsonBlocks (text : String) : List String :=
  (jsonBlockSpans text).map (·.text)

def firstJson (text : String) : Option Json :=
  (jsonBlockSpans text).findSome? (fun span => parseJsonSafe span.text)

private def nonToolBlockTypes : List String := [
  "text", "thinking", "reasoning", "redacted_thinking", "tool_result", "output_text", "input_text"
]

def callFromItem (path : JsonPath) (item : Json) (allowMissingName : Bool := false) : Option RawToolCall :=
  if !isJsonObj item then none
  else
    let typeSkip :=
      match getField? item "type" >>= getNonEmptyStr? with
      | some t => nonToolBlockTypes.contains (toLowerAscii t)
      | none => false
    if typeSkip then none
    else
      let fnCandidate := firstSomeOpt [
        getField? item "function",
        getField? item "function_call",
        getField? item "functionCall"
      ]
      let fn := match fnCandidate with
        | some j => if isJsonObj j then j else Json.mkObj []
        | none => Json.mkObj []
      let name? := firstSomeOpt [
        getField? item "name" >>= getNonEmptyStr?,
        getField? item "tool" >>= getNonEmptyStr?,
        getField? item "tool_name" >>= getNonEmptyStr?,
        getField? item "recipient_name" >>= getNonEmptyStr?,
        getField? fn "name" >>= getNonEmptyStr?
      ]
      let args := match firstSomeOpt [
        getField? item "arguments",
        getField? fn "arguments",
        getField? item "parameters",
        getField? item "args",
        getField? fn "args",
        getField? item "input",
        getField? fn "input"
      ] with
      | some v => v
      | none => Json.mkObj []
      let argsString := match args with
        | .str s => s
        | other => other.compress
      let cid := match firstSomeOpt [
        getField? item "id" >>= getNonEmptyStr?,
        getField? item "call_id" >>= getNonEmptyStr?,
        getField? fn "id" >>= getNonEmptyStr?
      ] with
      | some s => s
      | none => "call_model"
      match name? with
      | some name => some { id := cid, name := name, arguments := argsString, basePath := path }
      | none =>
        if allowMissingName then
          some { id := cid, name := "", arguments := argsString, basePath := path }
        else none

mutual
private def collectFromArray (basePath : JsonPath) (items : List Json) (remDepth : Nat) (allowMissingName : Bool := false) : Option (List RawToolCall) :=
  match remDepth with
  | 0 => none
  | rem' + 1 =>
    let (_, calls) := items.foldl (fun (acc : Nat × List RawToolCall) item =>
      let (idx, cs) := acc
      let itemPath := basePath ++ [.index idx]
      let cs' :=
        match callFromItem itemPath item allowMissingName with
        | some c => cs ++ [c]
        | none =>
          if isJsonObj item || isJsonArr item then
            match callsFromDataRem itemPath item rem' with
            | some nested => cs ++ nested
            | none => cs
          else cs
      (idx + 1, cs')
    ) (0, [])
    if calls.isEmpty then none else some calls

private def callsFromDataRem (basePath : JsonPath) (data : Json) (remDepth : Nat) : Option (List RawToolCall) :=
  match remDepth with
  | 0 => none
  | rem' + 1 =>
    match data with
    | .arr arr => collectFromArray basePath arr.toList rem' true
    | .obj _ =>
      let choicesCalls :=
        match getField? data "choices" >>= getArr? with
        | some arr =>
          let (_, cs) := arr.toList.foldl (fun (acc : Nat × List RawToolCall) c =>
            let (idx, out) := acc
            let cPath : JsonPath := (pushKey basePath "choices") ++ [JsonPathSegment.index idx]
            let out' :=
              if isJsonObj c then
                let (mPath, m) :=
                  match getField? c "message" with
                  | some msg => (pushKey cPath "message", msg)
                  | none =>
                    match getField? c "delta" with
                    | some d => (pushKey cPath "delta", d)
                    | none => (cPath, c)
                match callsFromDataRem mPath m rem' with
                | some nested => out ++ nested
                | none => out
              else out
            (idx + 1, out')
          ) (0, [])
          if cs.isEmpty then none else some cs
        | none => none
      match choicesCalls with
      | some cs => some cs
      | none =>
        let candCalls :=
          match getField? data "candidates" >>= getArr? with
          | some arr =>
            let (_, cs) := arr.toList.foldl (fun (acc : Nat × List RawToolCall) c =>
              let (idx, out) := acc
              let cPath : JsonPath := (pushKey basePath "candidates") ++ [JsonPathSegment.index idx]
              let out' :=
                if isJsonObj c then
                  let (mPath, m) :=
                    match getField? c "content" with
                    | some ct => (pushKey cPath "content", ct)
                    | none => (cPath, c)
                  match callsFromDataRem mPath m rem' with
                  | some nested => out ++ nested
                  | none => out
                else out
              (idx + 1, out')
            ) (0, [])
            if cs.isEmpty then none else some cs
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
              collectFromArray (pushKey basePath k) arr.toList rem' isExplicitTc
            | some c => if isJsonObj c then callsFromDataRem (pushKey basePath k) c rem' else none
            | none => none
          match containerCalls with
          | some cs => some cs
          | none =>
            let msgCalls :=
              match getField? data "message" with
              | some m => if isJsonObj m then callsFromDataRem (pushKey basePath "message") m rem' else none
              | none => none
            match msgCalls with
            | some cs => some cs
            | none =>
              match callFromItem basePath data false with
              | some c => some [c]
              | none => none
    | _ => none
end

def callsFromData (data : Json) (_depth : Nat := 0) : Option (List RawToolCall) :=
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

def coerceCalls (raw : String) : Option (List RawToolCall) :=
  let trimmed := trimStr raw
  if trimmed.isEmpty then none
  else
    let blocks := jsonBlocks trimmed
    let candidates := trimmed :: (blocks.filter (· != trimmed))
    candidates.findSome? (fun cand => parseJsonLenient cand >>= (fun parsed => callsFromData parsed 0))

-- XML & DSML markup extraction (Anthropic <function_calls>/<invoke>, <tool_use>, DeepSeek DSML)

private def findAttrName (attrs : String) : Option String :=
  match findSubstrCI? attrs "name" with
  | none => none
  | some idx =>
    let rest := (attrs.toList.drop (idx + 4)).dropWhile isWsChar
    match rest with
    | '=' :: r1 =>
      let r2 := r1.dropWhile isWsChar
      match r2 with
      | '"' :: r3 =>
        let val := r3.takeWhile (· != '"')
        if val.isEmpty then none else some (String.ofList val)
      | '\'' :: r3 =>
        let val := r3.takeWhile (· != '\'')
        if val.isEmpty then none else some (String.ofList val)
      | _ => none
    | _ => none

private def findTagBlocks (text : String) (tagNames : List String) : List (String × String × Nat × Nat) :=
  let arr := text.toList.toArray
  let lowerText := toLowerAscii text
  let lowerArr := lowerText.toList.toArray
  let rec matchOpenAt (pos : Nat) : Option (String × String × Nat) :=
    if h : pos < lowerArr.size then
      if lowerArr[pos] != '<' then none
      else
        let afterLt := skipWsArr lowerArr (pos + 1)
        tagNames.findSome? fun tag =>
          let tchars := tag.toList
          let sliceTag := sliceChars lowerArr afterLt (afterLt + tchars.length)
          if sliceTag == toLowerAscii tag then
            let afterTag := afterLt + tchars.length
            let okBound :=
              if hb : afterTag < lowerArr.size then
                let c := lowerArr[afterTag]
                isWsChar c || c == '>'
              else false
            if okBound then
              -- find '>'
              let rec findGt (k fuel : Nat) : Option Nat :=
                match fuel with
                | 0 => none
                | f' + 1 =>
                  if hk : k < arr.size then
                    if arr[k] == '>' then some k else findGt (k + 1) f'
                  else none
              match findGt afterTag (arr.size - afterTag + 1) with
              | some gt =>
                let attrs := sliceChars arr afterTag gt
                some (tag, attrs, gt + 1)
              | none => none
            else none
          else none
    else none
  let rec findClose (tag : String) (fromIdx fuel : Nat) : Option (Nat × Nat) :=
    match fuel with
    | 0 => none
    | f' + 1 =>
      if h : fromIdx < lowerArr.size then
        if lowerArr[fromIdx] == '<' then
          let i1 := skipWsArr lowerArr (fromIdx + 1)
          if h1 : i1 < lowerArr.size then
            if lowerArr[i1] == '/' then
              let i2 := skipWsArr lowerArr (i1 + 1)
              let tlow := toLowerAscii tag
              if sliceChars lowerArr i2 (i2 + tlow.length) == tlow then
                let i3 := skipWsArr lowerArr (i2 + tlow.length)
                if h3 : i3 < lowerArr.size then
                  if lowerArr[i3] == '>' then some (fromIdx, i3 + 1)
                  else findClose tag (fromIdx + 1) f'
                else findClose tag (fromIdx + 1) f'
              else findClose tag (fromIdx + 1) f'
            else findClose tag (fromIdx + 1) f'
          else none
        else findClose tag (fromIdx + 1) f'
      else none
  let rec scan (i fuel : Nat) (acc : List (String × String × Nat × Nat)) : List (String × String × Nat × Nat) :=
    match fuel with
    | 0 => acc.reverse
    | f' + 1 =>
      if hi : i < arr.size then
        match matchOpenAt i with
        | some (tag, attrs, bodyStart) =>
          match findClose tag bodyStart (arr.size - bodyStart + 1) with
          | some (bodyEnd, closeEnd) =>
            let body := sliceChars arr bodyStart bodyEnd
            scan closeEnd f' ((attrs, body, i, closeEnd) :: acc)
          | none => scan (i + 1) f' acc
        | none => scan (i + 1) f' acc
      else acc.reverse
  scan 0 (arr.size + 1) []

private def parseXmlCalls (inner : String) : Option (List RawToolCall) :=
  let invokeTags := [
    "antml:function", "antml:tool", "antml:invoke",
    "function", "tool", "invoke"
  ]
  let paramTags := ["antml:parameter", "parameter"]
  let blocks := findTagBlocks inner invokeTags
  let (_, calls) := blocks.foldl (fun (acc : Nat × List RawToolCall) (attrs, body, _, _) =>
    let (idx, out) := acc
    let call? : Option RawToolCall :=
      match findAttrName attrs with
      | none => none
      | some name =>
        let pblocks := findTagBlocks body paramTags
        let params := pblocks.filterMap fun (pattrs, pbody, _, _) =>
          (findAttrName pattrs).map fun pname => (pname, Json.str (trimStr pbody))
        let argsJson :=
          if !params.isEmpty then Json.mkObj params
          else match firstJson body with
            | some j => j
            | none => Json.mkObj []
        callFromItem [.index idx] (Json.mkObj [("name", Json.str name), ("arguments", argsJson)])
    match call? with
    | some c => (idx + 1, out ++ [c])
    | none => (idx + 1, out)
  ) (0, [])
  if !calls.isEmpty then some calls
  else coerceCalls inner

private def parseToolUseXml (text : String) : Option (List RawToolCall) :=
  let blocks := findTagBlocks text ["tool_use"]
  let (_, calls) := blocks.foldl (fun (acc : Nat × List RawToolCall) (_, body, _, _) =>
    let (idx, out) := acc
    let name? :=
      match findTagBlocks body ["name"] with
      | (_, nb, _, _) :: _ =>
        let t := trimStr nb
        if t.isEmpty then none else some t
      | [] => none
    let call? :=
      match name? with
      | none => none
      | some name =>
        let rawInput :=
          match findTagBlocks body ["input", "arguments", "args"] with
          | (_, ib, _, _) :: _ => trimStr ib
          | [] => ""
        let argsJson :=
          if rawInput.isEmpty then Json.mkObj []
          else match firstJson rawInput with
            | some j => j
            | none => Json.str rawInput
        callFromItem [.index idx] (Json.mkObj [("name", Json.str name), ("arguments", argsJson)])
    match call? with
    | some c => (idx + 1, out ++ [c])
    | none => (idx + 1, out)
  ) (0, [])
  if calls.isEmpty then none else some calls

def extractMarkupToolCalls (text : String) : Option (List RawToolCall) :=
  let xmlBlocks := findTagBlocks text ["antml:tool_calls", "antml:tool_call", "antml:function_calls", "antml:function_call", "tool_calls", "tool_call", "function_calls", "function_call"]
  let fromOuter := xmlBlocks.foldl (fun acc (_, inner, _, _) =>
    match parseXmlCalls inner with
    | some cs => acc ++ cs
    | none => acc
  ) []
  if !fromOuter.isEmpty then some fromOuter
  else match parseXmlCalls text with
  | some cs => some cs
  | none => parseToolUseXml text

def findDsmlToolCalls (text : String) : Option (List RawToolCall) :=
  match findSubstrCI? text "function" with
  | none => none
  | some idx =>
    let rest := String.ofList (text.toList.drop (idx + 8))
    let restTrim := trimLeftStr rest
    -- look for <|tool_sep|> or <|tool▁sep|>
    match findSubstr? restTrim "|>" with
    | none => none
    | some sepEnd =>
      let sepTag := String.ofList (restTrim.toList.take sepEnd)
      if containsSubstrCI sepTag "tool" && containsSubstrCI sepTag "sep" then
        let afterSep := trimLeftStr (String.ofList (restTrim.toList.drop (sepEnd + 2)))
        let nameChars := afterSep.toList.takeWhile (fun c => isWordChar c || c == '-' || c == '.')
        if nameChars.isEmpty then none
        else
          let name := String.ofList nameChars
          let afterName := String.ofList (afterSep.toList.drop nameChars.length)
          let arr := afterName.toList.toArray
          let opener? := (List.range arr.size).find? (fun k =>
            if hk : k < arr.size then arr[k] == '{' || arr[k] == '[' else false)
          let argsJson := match opener? with
            | some op =>
              match matchBracketArr arr op with
              | some cl =>
                match parseJsonSafe (sliceChars arr op (cl + 1)) with
                | some j => j
                | none => Json.mkObj []
              | none => Json.mkObj []
            | none => Json.mkObj []
          match callFromItem [] (Json.mkObj [("name", Json.str name), ("arguments", argsJson)]) with
          | some c => some [c]
          | none => none
      else none

def removeSpansText (text : String) (spans : List (Nat × Nat)) : String :=
  if spans.isEmpty then text
  else
    let arr := text.toList.toArray
    let sorted := spans.mergeSort (fun a b => a.1 < b.1)
    let (partsRev, cursor) := sorted.foldl (fun (acc : List String × Nat) (sp : Nat × Nat) =>
      let (ps, cur) := acc
      let ps1 := if sp.1 > cur then sliceChars arr cur sp.1 :: ps else ps
      let cur1 := if sp.2 > cur then sp.2 else cur
      (ps1, cur1)
    ) ([], 0)
    let partsRev1 := if cursor < arr.size then sliceChars arr cursor arr.size :: partsRev else partsRev
    joinWith "" partsRev1.reverse

private def removeOnceText (hay needle : String) : String :=
  match findSubstr? hay needle with
  | none => hay
  | some idx => removeSpansText hay [(idx, idx + needle.length)]

def extractMarkupToolCallsWithContent (text : String) : Option ParsedToolCalls :=
  let xmlBlocks := findTagBlocks text ["antml:tool_calls", "antml:tool_call", "antml:function_calls", "antml:function_call", "tool_calls", "tool_call", "function_calls", "function_call"]
  let (fromOuter, outerSpans) := xmlBlocks.foldl (fun (acc : List RawToolCall × List (Nat × Nat)) (_, inner, st, en) =>
    match parseXmlCalls inner with
    | some cs => (acc.1 ++ cs, (st, en) :: acc.2)
    | none => acc
  ) ([], [])
  if !fromOuter.isEmpty then
    some { content := trimStr (removeSpansText text outerSpans), toolCalls := some fromOuter }
  else
    let invokeBlocks := findTagBlocks text ["antml:function", "antml:tool", "antml:invoke", "function", "tool", "invoke"]
    let (fromInvoke, invSpans) := invokeBlocks.foldl (fun (acc : List RawToolCall × List (Nat × Nat)) (_, _, st, en) =>
      let fullTag := sliceChars text.toList.toArray st en
      match parseXmlCalls fullTag with
      | some cs => (acc.1 ++ cs, (st, en) :: acc.2)
      | none => acc
    ) ([], [])
    if !fromInvoke.isEmpty then
      some { content := trimStr (removeSpansText text invSpans), toolCalls := some fromInvoke }
    else
      let tuBlocks := findTagBlocks text ["tool_use"]
      let (fromTu, tuSpans) := tuBlocks.foldl (fun (acc : List RawToolCall × List (Nat × Nat)) (_, _, st, en) =>
        let fullTag := sliceChars text.toList.toArray st en
        match parseToolUseXml fullTag with
        | some cs => (acc.1 ++ cs, (st, en) :: acc.2)
        | none => acc
      ) ([], [])
      if !fromTu.isEmpty then
        some { content := trimStr (removeSpansText text tuSpans), toolCalls := some fromTu }
      else none

def parseToolCallsFromTokens (text : String) (tokens : List ResponseToken) : ParsedToolCalls :=
  if text.isEmpty then { content := text, toolCalls := none }
  else
    let normalized := normalizeNewlines text
    let codeBlocksRev := tokens.foldl (fun acc tok =>
      match tok with
      | .codeBlock _ srcKind lang code _ raw _ => (srcKind, lang, code, raw) :: acc
      | _ => acc
    ) []
    let fromBlocks := codeBlocksRev.findSome? (fun (srcKind, lang, code, raw) =>
      match coerceCalls code with
      | some cs => some { content := trimStr (removeOnceText normalized raw), toolCalls := some cs }
      | none =>
        if (srcKind == .toolCalls || toLowerAscii lang == "tool_calls" || toLowerAscii lang == "toolcalls") && isEmptyToolCallJson code then
          some { content := trimStr (removeOnceText normalized raw), toolCalls := none, isEmptyToolCalls := true }
        else none
    )
    match fromBlocks with
    | some res => res
    | none =>
      match extractMarkupToolCallsWithContent text with
      | some res => res
      | none =>
        match findDsmlToolCalls text with
        | some cs => { content := text, toolCalls := some cs }
        | none =>
          let fromSpans := (jsonBlockSpans text).findSome? (fun sp =>
            (coerceCalls sp.text).map fun cs =>
              { content := trimStr (removeSpansText text [(sp.start, sp.stop)]), toolCalls := some cs }
          )
          match fromSpans with
          | some res => res
          | none =>
            match parseJsonLenient text >>= (fun p => callsFromData p 0) with
            | some cs => { content := "", toolCalls := some cs }
            | none => { content := text, toolCalls := none }

end LeanServerParserModel
