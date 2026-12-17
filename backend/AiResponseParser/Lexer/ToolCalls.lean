module

public import ParseIt
public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.Lexer.Attrs
public import AiResponseParser.Lexer.Fences
public import LenientJsonParser
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.Lexer

open ParseIt
open ParseIt.Char
open AiResponseParser
open LenientJsonParser
open AiResponseParser.ParseItExtra

private partial def pXmlParam (openPfx closeTag : String.Slice) : CharP XmlToolParam := do
  discard <| stringCISlice openPfx
  let attrsRaw ← pTagAttrsUntilGt
  let name := (findTagAttr (parseTagAttrsSlice attrsRaw) ["name"]).getD "".toSlice
  let (_, val) ← captureSlice do
    while (← option? (lookAhead (stringCISlice closeTag))).isNone do
      discard <| anyToken
  discard <| stringCISlice closeTag
  return { name, value := val, attrsRaw }

private partial def pXmlInvoke (invokeOpen invokeClose paramOpen paramClose : String.Slice) : CharP XmlToolInvoke := do
  discard <| stringCISlice invokeOpen
  let attrsRaw ← pTagAttrsUntilGt
  let name := (findTagAttr (parseTagAttrsSlice attrsRaw) ["name"]).getD "".toSlice
  let mut params : Array XmlToolParam := #[]
  while true do
    ws
    if (← option? (stringCISlice invokeClose)).isSome then
      return { name, params }
    match ← option? (pXmlParam paramOpen paramClose) with
    | some p => params := params.push p
    | none => throwUnexpected
  throwUnexpected

private partial def pXmlToolCallsFor (dialect : XmlToolDialect)
    (rootOpen rootClose invokeOpen invokeClose paramOpen paramClose : String.Slice) : CharP ResponseToken := do
  let (invs, raw, st, en) ← withSpanSliceCap do
    discard <| stringCISlice rootOpen
    discard <| pTagAttrsUntilGt
    let mut invs : Array XmlToolInvoke := #[]
    while true do
      ws
      if (← option? (stringCISlice rootClose)).isSome then
        return invs
      match ← option? (pXmlInvoke invokeOpen invokeClose paramOpen paramClose) with
      | some inv => invs := invs.push inv
      | none => throwUnexpected
    throwUnexpected
  return .xmlToolCalls dialect invs true raw { startByte := st, stopByte := en }

private partial def pXmlInvokeFallback (invokeOpen invokeClose paramOpen paramClose : String.Slice) : CharP XmlToolInvoke := do
  discard <| stringCISlice invokeOpen
  let attrsRaw ← pTagAttrsUntilGt
  let name := (findTagAttr (parseTagAttrsSlice attrsRaw) ["name"]).getD "".toSlice
  if name.isEmpty then throwUnexpected
  let (params, bodySl) ← captureSlice do
    let mut params : Array XmlToolParam := #[]
    while true do
      ws
      if (← option? (lookAhead (stringCISlice invokeClose))).isSome then
        return params
      match ← option? (pXmlParam paramOpen paramClose) with
      | some p => params := params.push p
      | none => discard <| anyToken
    return params
  discard <| stringCISlice invokeClose
  if !params.isEmpty then
    return { name, params }
  else
    let trimmed := bodySl.trimAscii
    return { name, params := #[], rawArgsJson? := if trimmed.isEmpty then none else some trimmed }

def pBareInvokeTok : CharP ResponseToken := do
  let (inv, raw, st, en) ← withSpanSliceCap <| first [
    pXmlInvokeFallback "<invoke".toSlice "</invoke>".toSlice "<parameter".toSlice "</parameter>".toSlice,
    pXmlInvokeFallback "<function".toSlice "</function>".toSlice "<parameter".toSlice "</parameter>".toSlice,
    pXmlInvokeFallback "<tool".toSlice "</tool>".toSlice "<parameter".toSlice "</parameter>".toSlice
  ]
  return .xmlToolCalls .anthropicInvoke #[inv] true raw { startByte := st, stopByte := en }

private partial def pSimpleTagTextSliceCI (tags : List (String.Slice × String.Slice)) : CharP String.Slice := do
  let closeTag ← first (tags.map fun (openPfx, closeTag) => do
    discard <| stringCISlice openPfx
    discard <| pTagAttrsUntilGt
    return closeTag)
  let (_, sl) ← captureSlice do
    while (← option? (lookAhead (stringCISlice closeTag))).isNone do
      discard <| anyToken
  discard <| stringCISlice closeTag
  return sl

def pToolUseXmlTok : CharP ResponseToken := do
  let (inv, raw, st, en) ← withSpanSliceCap do
    discard <| stringCISlice "<tool_use".toSlice
    discard <| pTagAttrsUntilGt
    ws
    let name ← pSimpleTagTextSliceCI [("<name".toSlice, "</name>".toSlice)]
    ws
    let inputRaw := (← option? (pSimpleTagTextSliceCI [
      ("<input".toSlice, "</input>".toSlice),
      ("<arguments".toSlice, "</arguments>".toSlice),
      ("<args".toSlice, "</args>".toSlice)
    ])).getD "".toSlice
    ws
    discard <| stringCISlice "</tool_use>".toSlice
    let nameTrim := name.trimAscii
    if nameTrim.isEmpty then throwUnexpected
    let inpTrim := inputRaw.trimAscii
    return { name := nameTrim, params := #[], rawArgsJson? := if inpTrim.isEmpty then none else some inpTrim : XmlToolInvoke }
  return .xmlToolCalls .anthropicToolUse #[inv] true raw { startByte := st, stopByte := en }

-- ============================================================
-- DeepSeek V3 / V3.1 `<|tool_sep|>` / `<｜tool_sep｜>` Tool Calls
-- ============================================================

private def pVbar : CharP Char :=
  tokenFilter (fun c => c == '|' || c == '｜')

private def pSepChar : CharP Char :=
  tokenFilter (fun c => c == '_' || c == '▁' || c == '-')

private def pDsSpecialToken (first : String.Slice) (rest : Array String.Slice) : CharP Unit := do
  discard <| char '<'
  discard <| pVbar
  discard <| stringCISlice first
  for w in rest do
    discard <| pSepChar
    discard <| stringCISlice w
  discard <| pVbar
  discard <| char '>'

private def pDsToolCallsBegin : CharP Unit := pDsSpecialToken "tool".toSlice #["calls".toSlice, "begin".toSlice]
private def pDsToolCallsEnd : CharP Unit := pDsSpecialToken "tool".toSlice #["calls".toSlice, "end".toSlice]
private def pDsToolCallBegin : CharP Unit := pDsSpecialToken "tool".toSlice #["call".toSlice, "begin".toSlice]
private def pDsToolCallEnd : CharP Unit := pDsSpecialToken "tool".toSlice #["call".toSlice, "end".toSlice]
private def pDsToolSep : CharP Unit := pDsSpecialToken "tool".toSlice #["sep".toSlice]

private def pToolIdent : CharP String.Slice := do
  let (_, sl) ← captureSlice do
    discard <| tokenFilter (fun c => c.isAlpha || c == '_')
    discard <| dropMany (tokenFilter (fun c => c.isAlphanum || (c matches '_' | '-' | '.')))
  return sl

private partial def pRestToDsEndOrEof : CharP String.Slice := do
  let (_, sl) ← captureSlice do
    while true do
      if (← option? (lookAhead pDsToolCallEnd)).isSome ||
         (← option? (lookAhead pDsToolCallsEnd)).isSome then
        return ()
      match ← peekChar? with
      | none => return ()
      | some _ => discard <| anyToken
  return sl

private def pDsToolSepSingleCall : CharP XmlToolInvoke := do
  discard <| optional (pDsToolCallBegin *> ws)
  discard <| optional (stringCISlice "function".toSlice *> hws)
  let name ← first [
    (do pDsToolSep; hws; pToolIdent),
    (do let n ← pToolIdent; hws; pDsToolSep; return n)
  ]
  ws
  let argsJson ← first [
    (do
      let (_, code, closed) ← pFenceCore
      if !closed then throwUnexpected
      return code.trimAscii),
    balancedJsonTextSliceP,
    (do
      let raw ← pRestToDsEndOrEof
      let trimmed := raw.trimAscii
      if trimmed.isEmpty then return "{}".toSlice
      else if (parseJsonLenient trimmed.copy).isSome then return trimmed
      else throwUnexpected)
  ]
  ws
  discard <| optional pDsToolCallEnd
  return { name, params := #[], rawArgsJson? := some argsJson }

def pDeepseekToolSepTok : CharP ResponseToken := do
  let (invs, raw, st, en) ← withSpanSliceCap do
    let hasBegin := (← option? pDsToolCallsBegin).isSome
    if hasBegin then ws
    let firstInv ← pDsToolSepSingleCall
    let mut invs := #[firstInv]
    while true do
      ws
      match ← option? pDsToolSepSingleCall with
      | some nxt => invs := invs.push nxt
      | none => break
    ws
    discard <| optional pDsToolCallsEnd
    return invs
  return .xmlToolCalls .deepseekToolSep invs true raw { startByte := st, stopByte := en }

def pAngleToolCallsTok : CharP ResponseToken :=
  first [
    pXmlToolCallsFor .anthropic "<function_calls".toSlice "</function_calls>".toSlice "<invoke".toSlice "</invoke>".toSlice "<parameter".toSlice "</parameter>".toSlice,
    pXmlToolCallsFor .anthropicAntml "<antml:function_calls".toSlice "</antml:function_calls>".toSlice "<antml:invoke".toSlice "</antml:invoke>".toSlice "<antml:parameter".toSlice "</antml:parameter>".toSlice,
    pXmlToolCallsFor .deepseekDsml "<｜｜DSML｜｜ calls".toSlice "</｜｜DSML｜｜ calls>".toSlice "<｜｜DSML｜｜ invoke".toSlice "</｜｜DSML｜｜ invoke>".toSlice "<｜｜DSML｜｜ parameter".toSlice "</｜｜DSML｜｜ parameter>".toSlice,
    pBareInvokeTok,
    pToolUseXmlTok,
    pDeepseekToolSepTok
  ]

-- ============================================================
-- JSON Candidates (`tool_calls[:] ...` or bare `{...}` / `[...]`)
-- ============================================================

def pToolCallsJsonTok : CharP ResponseToken := do
  let (jsonStr, raw, st, en) ← withSpanSliceCap do
    discard <| stringCISlice "tool_calls".toSlice
    discard <| optional (char ':')
    hws
    discard <| char '\n'
    ws
    balancedJsonTextSliceP
  return .jsonCandidate true jsonStr raw { startByte := st, stopByte := en }

def pBareJsonCandidateTok : CharP ResponseToken := do
  let (jsonStr, raw, st, en) ← withSpanSliceCap <| first [
    balancedJsonTextSliceP,
    (do
      discard <| lookAhead (tokenFilter (fun c => c == '{' || c == '['))
      let rest ← takeRestToEofSlice
      if (parseJsonLenient rest.copy).isSome then return rest
      else throwUnexpected)
  ]
  return .jsonCandidate false jsonStr raw { startByte := st, stopByte := en }

end AiResponseParser.Lexer
