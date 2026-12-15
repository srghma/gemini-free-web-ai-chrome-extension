import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.Lexer.Attrs
import LeanServerParserModel.Lexer.Fences
import LeanServerParserModel.LenientJson
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.Lexer

open ParseIt
open ParseIt.Char
open LeanServerParserModel
open LeanServerParserModel.ParseItExtra

private partial def pXmlParam (openPfx closeTag : String) : CharP XmlToolParam := do
  discard <| stringCI openPfx
  let attrs ← pTagAttrsUntilGt
  let name := (findTagAttr attrs ["name"]).getD ""
  let mut val := ""
  while true do
    if (← option? (stringCI closeTag)).isSome then
      return { name, value := val, attrs }
    match ← peekChar? with
    | none => throwUnexpected
    | some c => discard <| anyToken; val := val.push c
  throwUnexpected

private partial def pXmlInvoke (invokeOpen invokeClose paramOpen paramClose : String) : CharP XmlToolInvoke := do
  discard <| stringCI invokeOpen
  let attrs ← pTagAttrsUntilGt
  let name := (findTagAttr attrs ["name"]).getD ""
  let mut params : List XmlToolParam := []
  while true do
    ws
    if (← option? (stringCI invokeClose)).isSome then
      return { name, params }
    match ← option? (pXmlParam paramOpen paramClose) with
    | some p => params := params ++ [p]
    | none => throwUnexpected
  throwUnexpected

private partial def pXmlToolCallsFor (dialect : XmlToolDialect)
    (rootOpen rootClose invokeOpen invokeClose paramOpen paramClose : String) : CharP ResponseToken := do
  let (invs, raw, st, en) ← withSpanCap do
    discard <| stringCI rootOpen
    discard <| pTagAttrsUntilGt
    let mut invs : List XmlToolInvoke := []
    while true do
      ws
      if (← option? (stringCI rootClose)).isSome then
        return invs
      match ← option? (pXmlInvoke invokeOpen invokeClose paramOpen paramClose) with
      | some inv => invs := invs ++ [inv]
      | none => throwUnexpected
    throwUnexpected
  return .xmlToolCalls dialect invs true raw { startByte := st, stopByte := en }

private partial def pXmlInvokeFallback (invokeOpen invokeClose paramOpen paramClose : String) : CharP XmlToolInvoke := do
  discard <| stringCI invokeOpen
  let attrs ← pTagAttrsUntilGt
  let name := (findTagAttr attrs ["name"]).getD ""
  if name.isEmpty then throwUnexpected
  let mut params : List XmlToolParam := []
  let mut rawBody := ""
  while true do
    ws
    if (← option? (stringCI invokeClose)).isSome then
      if !params.isEmpty then
        return { name, params }
      else
        let trimmed := trimStr rawBody
        return { name, rawArgsJson? := if trimmed.isEmpty then none else some trimmed }
    match ← option? (pXmlParam paramOpen paramClose) with
    | some p => params := params ++ [p]
    | none =>
      match ← peekChar? with
      | none => throwUnexpected
      | some c => discard <| anyToken; rawBody := rawBody.push c
  throwUnexpected

def pBareInvokeTok : CharP ResponseToken := do
  let (inv, raw, st, en) ← withSpanCap <| first [
    pXmlInvokeFallback "<invoke" "</invoke>" "<parameter" "</parameter>",
    pXmlInvokeFallback "<function" "</function>" "<parameter" "</parameter>",
    pXmlInvokeFallback "<tool" "</tool>" "<parameter" "</parameter>"
  ]
  return .xmlToolCalls .anthropicInvoke [inv] true raw { startByte := st, stopByte := en }

private def pSimpleTagTextCI (tagNames : List String) : CharP String := do
  let chosen ← first (tagNames.map fun t => do
    discard <| stringCI s!"<{t}"
    discard <| pTagAttrsUntilGt
    return t)
  let mut acc := ""
  while true do
    if (← option? (stringCI s!"</{chosen}>")).isSome then
      return acc
    match ← peekChar? with
    | none => throwUnexpected
    | some c => discard <| anyToken; acc := acc.push c
  throwUnexpected

def pToolUseXmlTok : CharP ResponseToken := do
  let (inv, raw, st, en) ← withSpanCap do
    discard <| stringCI "<tool_use"
    discard <| pTagAttrsUntilGt
    ws
    let name ← pSimpleTagTextCI ["name"]
    ws
    let inputRaw := (← option? (pSimpleTagTextCI ["input", "arguments", "args"])).getD ""
    ws
    discard <| stringCI "</tool_use>"
    let nameTrim := trimStr name
    if nameTrim.isEmpty then throwUnexpected
    let inpTrim := trimStr inputRaw
    return { name := nameTrim, rawArgsJson? := if inpTrim.isEmpty then none else some inpTrim : XmlToolInvoke }
  return .xmlToolCalls .anthropicToolUse [inv] true raw { startByte := st, stopByte := en }

-- ============================================================
-- DeepSeek V3 / V3.1 `<|tool_sep|>` / `<｜tool_sep｜>` Tool Calls
-- ============================================================

private def pVbar : CharP Char :=
  tokenFilter (fun c => c == '|' || c == '｜')

private def pSepChar : CharP Char :=
  tokenFilter (fun c => c == '_' || c == '▁' || c == '-')

private def pDsSpecialToken (words : List String) : CharP Unit := do
  discard <| char '<'
  discard <| pVbar
  match words with
  | [] => throwUnexpected
  | w :: wsRest =>
    discard <| stringCI w
    for part in wsRest do
      discard <| pSepChar
      discard <| stringCI part
  discard <| pVbar
  discard <| char '>'

private def pDsToolCallsBegin : CharP Unit := pDsSpecialToken ["tool", "calls", "begin"]
private def pDsToolCallsEnd : CharP Unit := pDsSpecialToken ["tool", "calls", "end"]
private def pDsToolCallBegin : CharP Unit := pDsSpecialToken ["tool", "call", "begin"]
private def pDsToolCallEnd : CharP Unit := pDsSpecialToken ["tool", "call", "end"]
private def pDsToolSep : CharP Unit := pDsSpecialToken ["tool", "sep"]

private def pToolIdent : CharP String := do
  let c0 ← tokenFilter (fun c => isAsciiAlpha c || c == '_')
  let rest ← takeWhileChar (fun c => isAsciiAlnum c || c == '_' || c == '-' || c == '.')
  return (String.singleton c0) ++ rest

private def pRestToDsEndOrEof : CharP String := do
  let mut acc := ""
  while true do
    if (← option? (lookAhead pDsToolCallEnd)).isSome ||
       (← option? (lookAhead pDsToolCallsEnd)).isSome then
      return acc
    match ← peekChar? with
    | none => return acc
    | some c => discard <| anyToken; acc := acc.push c
  return acc

private def pDsToolSepSingleCall : CharP XmlToolInvoke := do
  discard <| optional (pDsToolCallBegin *> ws)
  discard <| optional (stringCI "function" *> hws)
  let name ← first [
    (do pDsToolSep; hws; pToolIdent),
    (do let n ← pToolIdent; hws; pDsToolSep; return n)
  ]
  ws
  let argsJson ← first [
    (do
      let (_, code, closed) ← pFenceCore
      if !closed then throwUnexpected
      return trimStr code),
    balancedJsonTextP,
    (do
      let raw ← pRestToDsEndOrEof
      let trimmed := trimStr raw
      if trimmed.isEmpty then return "{}"
      else if (parseJsonLenient trimmed).isSome then return trimmed
      else throwUnexpected)
  ]
  ws
  discard <| optional pDsToolCallEnd
  return { name, rawArgsJson? := some argsJson }

def pDeepseekToolSepTok : CharP ResponseToken := do
  let (invs, raw, st, en) ← withSpanCap do
    let hasBegin := (← option? pDsToolCallsBegin).isSome
    if hasBegin then ws
    let firstInv ← pDsToolSepSingleCall
    let mut invs := [firstInv]
    while true do
      ws
      match ← option? pDsToolSepSingleCall with
      | some nxt => invs := invs ++ [nxt]
      | none => break
    ws
    discard <| optional pDsToolCallsEnd
    return invs
  return .xmlToolCalls .deepseekToolSep invs true raw { startByte := st, stopByte := en }

def pAngleToolCallsTok : CharP ResponseToken :=
  first [
    pXmlToolCallsFor .anthropic "<function_calls" "</function_calls>" "<invoke" "</invoke>" "<parameter" "</parameter>",
    pXmlToolCallsFor .anthropicAntml "<antml:function_calls" "</antml:function_calls>" "<antml:invoke" "</antml:invoke>" "<antml:parameter" "</antml:parameter>",
    pXmlToolCallsFor .deepseekDsml "<｜｜DSML｜｜ calls" "</｜｜DSML｜｜ calls>" "<｜｜DSML｜｜ invoke" "</｜｜DSML｜｜ invoke>" "<｜｜DSML｜｜ parameter" "</｜｜DSML｜｜ parameter>",
    pBareInvokeTok,
    pToolUseXmlTok,
    pDeepseekToolSepTok
  ]

-- ============================================================
-- JSON Candidates (`tool_calls[:] ...` or bare `{...}` / `[...]`)
-- ============================================================

def pToolCallsJsonTok : CharP ResponseToken := do
  let (jsonStr, raw, st, en) ← withSpanCap do
    discard <| stringCI "tool_calls"
    discard <| optional (char ':')
    hws
    discard <| char '\n'
    ws
    balancedJsonTextP
  return .jsonCandidate true jsonStr raw { startByte := st, stopByte := en }

def pBareJsonCandidateTok : CharP ResponseToken := do
  let (jsonStr, raw, st, en) ← withSpanCap <| first [
    balancedJsonTextP,
    (do
      discard <| lookAhead (tokenFilter (fun c => c == '{' || c == '['))
      let rest ← takeRestToEof
      if (parseJsonLenient rest).isSome then return rest
      else throwUnexpected)
  ]
  return .jsonCandidate false jsonStr raw { startByte := st, stopByte := en }

end LeanServerParserModel.Lexer
