import ParseIt
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.KnownCodeLanguages.FromToFence
import LeanServerParserModel.MultilineCodeBlocks
import LeanServerParserModel.StringUtils
import LeanServerParserModel.LenientJson

namespace LeanServerParserModel

open ParseIt
open ParseIt.Char
open LeanServerParserModel.Lexer
open LeanServerParserModel.KnownCodeLanguages

abbrev LexP (α : Type) := Parser (Error.Basic CharIterator) CharIterator Char α

instance {α : Type} : Inhabited (LexP α) := ⟨throwUnexpected⟩

private def peekLex : LexP (Option Char) :=
  option? (lookAhead anyToken)

private def hws : LexP Unit :=
  discard <| dropMany (tokenFilter isSpaceOrTab)

private def ws : LexP Unit :=
  discard <| dropMany (tokenFilter isWsChar)

private def charCI (c : Char) : LexP Char :=
  tokenFilter (fun ch => toLowerChar ch == toLowerChar c)

private def stringCI (s : String) : LexP String := do
  let mut acc := ""
  for c in s.toList do
    let ch ← charCI c
    acc := acc.push ch
  return acc

private def takeLineChars : LexP String := do
  let mut acc := ""
  while true do
    match ← peekLex with
    | none => return acc
    | some '\n' => return acc
    | some c =>
      discard <| anyToken
      acc := acc.push c
  return acc

private def parseTagAttrsStr (raw : String) : List TagAttr :=
  (splitWs (trimStr raw)).map fun tok =>
    match tok.splitOn "=" with
    | [k, v] => { key? := some (toLowerAscii k), value := stripOuterQuotes v }
    | k :: rest =>
      if rest.isEmpty then { key? := none, value := stripOuterQuotes k }
      else { key? := some (toLowerAscii k), value := stripOuterQuotes ("=".intercalate rest) }
    | [] => { key? := none, value := "" }

private def parseFenceInfo (tickCount : Nat) (rawInfo : String) : FenceInfo :=
  let toks := splitWs (trimStr rawInfo)
  match toks with
  | [] => { tickCount, rawInfo, langToken? := none, knownLang? := none, attrs := [] }
  | first :: rest =>
    if first.contains '=' then
      { tickCount, rawInfo, langToken? := none, knownLang? := none, attrs := parseTagAttrsStr rawInfo }
    else
      let lang := toLowerAscii first
      { tickCount
        rawInfo
        langToken? := some lang
        knownLang? := KnownCodeLang.fromFenceTag? lang
        attrs := parseTagAttrsStr (" ".intercalate rest) }

-- ============================================================
-- Fences (` ```...``` ` multiline or single-line inline ` ```foo``` `)
-- ============================================================

private def pBacktickRun3 : LexP Nat := do
  discard <| string "```"
  let mut n : Nat := 3
  while (← peekLex) == some '`' do
    discard <| anyToken
    n := n + 1
  return n

private def pInlineSameLineFence (_tickCount : Nat) : LexP (String × Bool) := do
  let mut acc := ""
  while true do
    match ← peekLex with
    | none => throwUnexpected
    | some '\n' => throwUnexpected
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

private def pFenceCore : LexP (FenceInfo × String × Bool) := do
  let tickCount ← pBacktickRun3
  match ← option? (pInlineSameLineFence tickCount) with
  | some (inlineBody, closed) =>
    let info : FenceInfo := { tickCount, rawInfo := "", langToken? := none, knownLang? := none, attrs := [] }
    return (info, inlineBody, closed)
  | none =>
    let rawInfo ← takeLineChars
    let info := parseFenceInfo tickCount rawInfo
    match ← peekLex with
    | none => return (info, "", false)
    | some '\n' =>
      discard <| anyToken
      let spec := (info.knownLang?.map KnownCodeLang.lexSpec).getD {}
      let (body, closed) ← parseFenceBodyWithSpec spec
      return (info, body, closed)
    | some _ => throwUnexpected

private def pFenceTok : LexP ResponseToken := do
  let (((info, body, closed), sl), st, en) ← withSpan (captureSlice pFenceCore)
  return .fence info body closed sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

-- ============================================================
-- Directives (`CD`, `DELETE`, `WRITE`, `EXECUTE`, `IGNORE_PREV`)
-- ============================================================

private def isValidTimeoutToken (s : String) : Bool :=
  if s.isEmpty then false
  else
    let cs := s.toList
    let body := match cs.reverse with
      | c :: r => if c == 's' || c == 'm' || c == 'h' || c == 'd' then r.reverse else cs
      | [] => []
    !body.isEmpty && match (String.ofList body).splitOn "." with
      | [a] => !a.isEmpty && a.toList.all isAsciiDigit
      | [a, b] => !a.isEmpty && !b.isEmpty && a.toList.all isAsciiDigit && b.toList.all isAsciiDigit
      | _ => false

private def pValidWritePath : LexP String := do
  let mut acc := ""
  while true do
    match ← peekLex with
    | some c =>
      if !isWsChar c && c != '`' && c != '\'' && c != '"' then
        discard <| anyToken
        acc := acc.push c
      else break
    | none => break
  let cleaned := stripMatchingQuotesOrBackticks acc
  if cleaned.isEmpty || cleaned == "." || cleaned == ".." ||
     startsWithCI cleaned "http://" || startsWithCI cleaned "https://" then
    throwUnexpected
  return cleaned

private def pWriteFollowedByFenceLookahead : LexP Unit := lookAhead do
  hws
  first [
    discard <| string "```",
    do
      discard <| char '\n'
      ws
      first [
        discard <| string "```",
        discard <| string "IGNORE_PREV",
        discard <| stringCI "<CodeBlock"
      ]
  ]

private def pWriteDirective : LexP Directive := do
  discard <| string "WRITE"
  discard <| tokenFilter isSpaceOrTab
  hws
  discard <| optional (do discard <| string "TO"; discard <| tokenFilter isSpaceOrTab; hws)
  let path ← pValidWritePath
  pWriteFollowedByFenceLookahead
  return .write path

private def pLineStartDirective : LexP Directive := do
  first [
    do
      discard <| string "IGNORE_PREV"
      hws
      match ← peekLex with | none => pure () | some '\n' => pure () | _ => throwUnexpected
      return .ignorePrev,
    do
      discard <| string "EXECUTE(timeout="
      let mut tv := ""
      while (← peekLex) != some ')' do
        match ← peekLex with
        | none => throwUnexpected
        | some '\n' => throwUnexpected
        | some c => discard <| anyToken; tv := tv.push c
      discard <| char ')'
      hws
      match ← peekLex with | none => pure () | some '\n' => pure () | _ => throwUnexpected
      if isValidTimeoutToken tv then return .execute (some tv) else throwUnexpected,
    do
      discard <| string "EXECUTE"
      hws
      match ← peekLex with | none => pure () | some '\n' => pure () | _ => throwUnexpected
      return .execute none,
    do
      discard <| string "CD"
      discard <| tokenFilter isSpaceOrTab
      hws
      let line ← takeLineChars
      let p := stripOuterQuotes line
      if p.isEmpty then throwUnexpected else return .cd p,
    do
      discard <| string "DELETE"
      discard <| tokenFilter isSpaceOrTab
      hws
      let line ← takeLineChars
      let p := stripMatchingQuotesOrBackticks (trimStr line)
      if p.isEmpty || p.toList.any isWsChar then throwUnexpected else return .delete p
  ]

private def pSimpleXmlDirective : LexP ResponseToken := do
  let ((dir, sl), st, en) ← withSpan (captureSlice do
    first [
      do
        discard <| stringCI "<CD>"
        let mut inner := ""
        while true do
          if (← option? (stringCI "</CD>")).isSome then break
          match ← peekLex with
          | none | some '\n' | some '<' => throwUnexpected
          | some c => discard <| anyToken; inner := inner.push c
        let p := trimStr inner
        if p.isEmpty then throwUnexpected else return Directive.cd p,
      do
        discard <| stringCI "<DELETE>"
        let mut inner := ""
        while true do
          if (← option? (stringCI "</DELETE>")).isSome then break
          match ← peekLex with
          | none | some '\n' | some '<' => throwUnexpected
          | some c => discard <| anyToken; inner := inner.push c
        let p := trimStr inner
        if p.isEmpty then throwUnexpected else return Directive.delete p
    ])
  return .directive dir sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

-- ============================================================
-- XML Command Blocks (`<EXECUTE>`, `<WRITE>`, `<CodeBlock>`)
-- ============================================================

private def pXmlOpenHeader (tagName : String) : LexP String := do
  discard <| char '<'
  discard <| stringCI tagName
  match ← peekLex with
  | some '>' => discard <| anyToken; return ""
  | some c =>
    if isWsChar c then
      let mut attrs := ""
      while true do
        match ← peekLex with
        | none => throwUnexpected
        | some '>' => discard <| anyToken; return attrs
        | some ch => discard <| anyToken; attrs := attrs.push ch
      throwUnexpected
    else throwUnexpected
  | none => throwUnexpected

private def pInterruptingXmlOpen : LexP Unit := lookAhead do
  first [
    discard <| pXmlOpenHeader "EXECUTE",
    discard <| pXmlOpenHeader "WRITE",
    discard <| pXmlOpenHeader "CodeBlock"
  ]

private def pXmlCloseTag (tagName : String) : LexP Unit := do
  discard <| stringCI s!"</{tagName}>"

private partial def pXmlBodyAndClose (tagName : String) : LexP (XmlBody × XmlTermination) := do
  -- Optional inner fence inside XML tag (e.g. `<EXECUTE>\n```bash\n...\n```\n</EXECUTE>`)
  let fenced? ← option? do
    ws
    let (info, code, closed) ← pFenceCore
    if !closed then throwUnexpected
    ws
    pXmlCloseTag tagName
    return XmlBody.fenced info (trimStr code)
  match fenced? with
  | some b => return (b, .closed)
  | none =>
    let mut acc := ""
    while true do
      if (← option? (pXmlCloseTag tagName)).isSome then
        return (.raw (trimStr acc), .closed)
      if (← option? pInterruptingXmlOpen).isSome then
        return (.raw (trimStr acc), .interrupted)
      match ← peekLex with
      | none => return (.raw (trimStr acc), .eof)
      | some c =>
        discard <| anyToken
        acc := acc.push c
    return (.raw (trimStr acc), .eof)

private def pXmlBlockTok : LexP ResponseToken := do
  let (((kind, body, term), sl), st, en) ← withSpan (captureSlice do
    first [
      do
        let attrsRaw ← pXmlOpenHeader "EXECUTE"
        let (body, term) ← pXmlBodyAndClose "EXECUTE"
        return (XmlBlockKind.execute (parseTagAttrsStr attrsRaw), body, term),
      do
        let pathRaw ← pXmlOpenHeader "WRITE"
        let path := trimStr pathRaw
        if path.isEmpty || path.toList.any isWsChar then throwUnexpected
        let (body, term) ← pXmlBodyAndClose "WRITE"
        return (XmlBlockKind.write path, body, term),
      do
        let attrsRaw ← pXmlOpenHeader "CodeBlock"
        let (body, term) ← pXmlBodyAndClose "CodeBlock"
        return (XmlBlockKind.codeBlock (parseTagAttrsStr attrsRaw), body, term)
    ])
  return .xmlBlock kind body term sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

-- ============================================================
-- XML / DSML Tool Calls
-- ============================================================

private def pTagAttrsUntilGt : LexP (List TagAttr) := do
  let mut raw := ""
  while true do
    match ← peekLex with
    | none => throwUnexpected
    | some '>' => discard <| anyToken; return parseTagAttrsStr raw
    | some c => discard <| anyToken; raw := raw.push c
  throwUnexpected

private def findAttr (attrs : List TagAttr) (key : String) : Option String :=
  attrs.findSome? fun a => if a.key? == some key then some a.value else none

private partial def pXmlParam (openPfx closeTag : String) : LexP XmlToolParam := do
  discard <| stringCI openPfx
  let attrs ← pTagAttrsUntilGt
  let name := (findAttr attrs "name").getD ""
  let mut val := ""
  while true do
    if (← option? (stringCI closeTag)).isSome then
      return { name, value := val, attrs }
    match ← peekLex with
    | none => throwUnexpected
    | some c => discard <| anyToken; val := val.push c
  throwUnexpected

private partial def pXmlInvoke (invokeOpen invokeClose paramOpen paramClose : String) : LexP XmlToolInvoke := do
  discard <| stringCI invokeOpen
  let attrs ← pTagAttrsUntilGt
  let name := (findAttr attrs "name").getD ""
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
    (rootOpen rootClose invokeOpen invokeClose paramOpen paramClose : String) : LexP ResponseToken := do
  let ((invokes, sl), st, en) ← withSpan (captureSlice do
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
    throwUnexpected)
  return .xmlToolCalls dialect invokes true sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

private partial def pXmlInvokeFallback (invokeOpen invokeClose paramOpen paramClose : String) : LexP XmlToolInvoke := do
  discard <| stringCI invokeOpen
  let attrs ← pTagAttrsUntilGt
  let name := (findAttr attrs "name").getD ""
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
      match ← peekLex with
      | none => throwUnexpected
      | some c => discard <| anyToken; rawBody := rawBody.push c
  throwUnexpected

private def pBareInvokeTok : LexP ResponseToken := do
  let ((inv, sl), st, en) ← withSpan (captureSlice do
    first [
      pXmlInvokeFallback "<invoke" "</invoke>" "<parameter" "</parameter>",
      pXmlInvokeFallback "<function" "</function>" "<parameter" "</parameter>",
      pXmlInvokeFallback "<tool" "</tool>" "<parameter" "</parameter>"
    ])
  return .xmlToolCalls .anthropicInvoke [inv] true sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

private def pSimpleTagTextCI (tagNames : List String) : LexP String := do
  let chosen ← first (tagNames.map fun t => do
    discard <| stringCI s!"<{t}"
    discard <| pTagAttrsUntilGt
    return t)
  let mut acc := ""
  while true do
    if (← option? (stringCI s!"</{chosen}>")).isSome then
      return acc
    match ← peekLex with
    | none => throwUnexpected
    | some c => discard <| anyToken; acc := acc.push c
  throwUnexpected

private def pToolUseXmlTok : LexP ResponseToken := do
  let ((inv, sl), st, en) ← withSpan (captureSlice do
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
    return { name := nameTrim, rawArgsJson? := if inpTrim.isEmpty then none else some inpTrim : XmlToolInvoke })
  return .xmlToolCalls .anthropicToolUse [inv] true sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

-- ============================================================
-- DeepSeek V3 / V3.1 `<|tool_sep|>` / `<｜tool_sep｜>` Tool Calls
-- ============================================================

private def pVbar : LexP Char :=
  tokenFilter (fun c => c == '|' || c == '｜')

private def pSepChar : LexP Char :=
  tokenFilter (fun c => c == '_' || c == '▁' || c == '-')

private def pDsSpecialToken (words : List String) : LexP Unit := do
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

private def pDsToolCallsBegin : LexP Unit := pDsSpecialToken ["tool", "calls", "begin"]
private def pDsToolCallsEnd : LexP Unit := pDsSpecialToken ["tool", "calls", "end"]
private def pDsToolCallBegin : LexP Unit := pDsSpecialToken ["tool", "call", "begin"]
private def pDsToolCallEnd : LexP Unit := pDsSpecialToken ["tool", "call", "end"]
private def pDsToolSep : LexP Unit := pDsSpecialToken ["tool", "sep"]

private def pToolIdent : LexP String := do
  let c0 ← tokenFilter (fun c => isAsciiAlpha c || c == '_')
  let mut acc := String.singleton c0
  while true do
    match ← peekLex with
    | some c =>
      if isAsciiAlnum c || c == '_' || c == '-' || c == '.' then
        discard <| anyToken
        acc := acc.push c
      else break
    | none => break
  return acc

private def pRestToDsEndOrEof : LexP String := do
  let mut acc := ""
  while true do
    if (← option? (lookAhead pDsToolCallEnd)).isSome ||
       (← option? (lookAhead pDsToolCallsEnd)).isSome then
      return acc
    match ← peekLex with
    | none => return acc
    | some c => discard <| anyToken; acc := acc.push c
  return acc

private def pDsToolSepSingleCall (pBalanced : LexP String) : LexP XmlToolInvoke := do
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
    pBalanced,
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

private def pDeepseekToolSepTok (pBalanced : LexP String) : LexP ResponseToken := do
  let ((invs, sl), st, en) ← withSpan (captureSlice do
    let hasBegin := (← option? pDsToolCallsBegin).isSome
    if hasBegin then ws
    let firstInv ← pDsToolSepSingleCall pBalanced
    let mut invs := [firstInv]
    while true do
      ws
      match ← option? (pDsToolSepSingleCall pBalanced) with
      | some nxt => invs := invs ++ [nxt]
      | none => break
    ws
    discard <| optional pDsToolCallsEnd
    return invs)
  return .xmlToolCalls .deepseekToolSep invs true sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

private def pXmlToolCallsTok (pBalanced : LexP String) : LexP ResponseToken :=
  first [
    pXmlToolCallsFor .anthropic "<function_calls" "</function_calls>" "<invoke" "</invoke>" "<parameter" "</parameter>",
    pXmlToolCallsFor .anthropicAntml "<antml:function_calls" "</antml:function_calls>" "<antml:invoke" "</antml:invoke>" "<antml:parameter" "</antml:parameter>",
    pXmlToolCallsFor .deepseekDsml "<｜｜DSML｜｜ calls" "</｜｜DSML｜｜ calls>" "<｜｜DSML｜｜ invoke" "</｜｜DSML｜｜ invoke>" "<｜｜DSML｜｜ parameter" "</｜｜DSML｜｜ parameter>",
    pBareInvokeTok,
    pToolUseXmlTok,
    pDeepseekToolSepTok pBalanced
  ]

-- ============================================================
-- JSON Candidates (`tool_calls[:] ...` or bare `{...}` / `[...]`)
-- ============================================================

private def pBalancedJson : LexP String := do
  let opener ← tokenFilter (fun c => c == '{' || c == '[')
  let closer := if opener == '{' then '}' else ']'
  let (_, sl) ← captureSlice do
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
        if ch == '"' || ch == '\'' then quote := some ch
        else if ch == opener then depth := depth + 1
        else if ch == closer then depth := depth - 1
  return (String.singleton opener) ++ sl.copy

private def pToolCallsJsonTok : LexP ResponseToken := do
  let ((jsonStr, sl), st, en) ← withSpan (captureSlice do
    discard <| stringCI "tool_calls"
    discard <| optional (char ':')
    hws
    discard <| char '\n'
    ws
    pBalancedJson)
  return .jsonCandidate true jsonStr sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

private def pRestToEof : LexP String := do
  let mut acc := ""
  while true do
    match ← peekLex with
    | none => return acc
    | some c => discard <| anyToken; acc := acc.push c
  return acc

private def pBareJsonCandidateTok : LexP ResponseToken := do
  let ((jsonStr, sl), st, en) ← withSpan (captureSlice do
    first [
      pBalancedJson,
      (do
        discard <| lookAhead (tokenFilter (fun c => c == '{' || c == '['))
        let rest ← pRestToEof
        if (parseJsonLenient rest).isSome then return rest
        else throwUnexpected)
    ])
  return .jsonCandidate false jsonStr sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }

-- ============================================================
-- `<escape>...</escape>` wrapper (backtracks cleanly on prose)
-- ============================================================

private def pEscapedBlockToks : LexP (List ResponseToken) := do
  discard <| stringCI "<escape>"
  ws
  let toks ← first [
    (do let t ← pXmlBlockTok; return [t]),
    (do let t ← pSimpleXmlDirective; return [t]),
    (do
      let ((d, sl), st, en) ← withSpan (captureSlice pLineStartDirective)
      let dTok := ResponseToken.directive d sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }
      ws
      match ← option? pFenceTok with
      | some fTok => return [dTok, fTok]
      | none => return [dTok])
  ]
  ws
  discard <| stringCI "</escape>"
  return toks

-- ============================================================
-- Top-level ParseIt lexer loop
-- ============================================================

private def pStructuredToks (atLineStart : Bool) : LexP (List ResponseToken) :=
  first [
    pEscapedBlockToks,
    (do let t ← pFenceTok; return [t]),
    (do let t ← pXmlToolCallsTok pBalancedJson; return [t]),
    (do let t ← pXmlBlockTok; return [t]),
    (do let t ← pSimpleXmlDirective; return [t]),
    (do
      let ((d, sl), st, en) ← withSpan (captureSlice pWriteDirective)
      return [.directive d sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }]),
    if atLineStart then
      first [
        (do let t ← pToolCallsJsonTok; return [t]),
        (do
          let ((d, sl), st, en) ← withSpan (captureSlice pLineStartDirective)
          return [.directive d sl.copy { startByte := st.byteIdx, stopByte := en.byteIdx }]),
        (do let t ← pBareJsonCandidateTok; return [t])
      ]
    else throwUnexpected
  ]

private def lexAllTokensP : LexP (Array ResponseToken) := do
  let mut out : Array ResponseToken := (#[]).markLinear
  let mut proseBuf := ""
  let mut proseStart : Nat := 0
  let mut proseEnd : Nat := 0
  let mut atLineStart := true
  while (← peekLex).isSome do
    let matched? ← option? (pStructuredToks atLineStart)
    match matched? with
    | some toks =>
      if !proseBuf.isEmpty then
        out := out.push (.prose proseBuf { startByte := proseStart, stopByte := proseEnd })
        proseBuf := ""
      for t in toks do
        out := out.push t
      atLineStart := false
    | none =>
      let (c, st, en) ← withSpan anyToken
      if proseBuf.isEmpty then proseStart := st.byteIdx
      proseBuf := proseBuf.push c
      proseEnd := en.byteIdx
      if c == '\n' then atLineStart := true
      else if !isSpaceOrTab c then atLineStart := false
  if !proseBuf.isEmpty then
    out := out.push (.prose proseBuf { startByte := proseStart, stopByte := proseEnd })
  return out

def scanResponseTokens (rawText : String) : List ResponseToken :=
  if rawText.isEmpty then []
  else
    let normalized := normalizeNewlines rawText
    match Parser.parseString lexAllTokensP normalized with
    | .ok arr => arr.toList
    | .error _ => []

/-- Used by `CommandParser` on non-doc fenced code blocks to unwrap `<EXECUTE>` or `<escape><EXECUTE>`. -/
def parseEmbeddedXmlCommand? (code : String) : Option ResponseToken :=
  let trimmed := trimStr code
  if trimmed.isEmpty then none
  else
    let p : LexP ResponseToken := do
      let toks ← first [pEscapedBlockToks, (do let t ← pXmlBlockTok; return [t])]
      ws
      endOfInput
      match toks with
      | [t@(.xmlBlock (.execute _) _ _ _ _)] => return t
      | _ => throwUnexpected
    match Parser.parseString p trimmed with
    | .ok tok => some tok
    | .error _ => none

end LeanServerParserModel
