module

-- ==== FILE: backend/AiResponseParser/Lexer/XmlBlocks.lean ====
public import ParseIt
public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.Lexer.Attrs
public import AiResponseParser.Lexer.Fences
public import AiResponseParser.Lexer.Directives
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.Lexer

open ParseIt
open ParseIt.Char
open AiResponseParser
open AiResponseParser.ParseItExtra

private def pXmlOpenHeader (tagName : String.Slice) : CharP String.Slice := do
  discard <| char '<'
  discard <| stringCISlice tagName
  match ← peekChar? with
  | some '>' => discard <| anyToken; return "".toSlice
  | some c =>
    if c.isWhitespace then
      let attrs ← takeWhileCharSlice (· != '>')
      discard <| char '>'
      return attrs
    else throwUnexpected
  | none => throwUnexpected

private def pInterruptingXmlOpen : CharP Unit := lookAhead do
  first [
    discard <| pXmlOpenHeader "EXECUTE".toSlice,
    discard <| pXmlOpenHeader "WRITE".toSlice,
    discard <| pXmlOpenHeader "CodeBlock".toSlice
  ]

private def pXmlCloseTag (closeTag : String.Slice) : CharP Unit :=
  discard <| stringCISlice closeTag

private partial def scanXmlRawBody (closeTag : String.Slice) : CharP XmlTermination := do
  while true do
    if (← option? (lookAhead (pXmlCloseTag closeTag))).isSome then
      return .closed
    if (← option? pInterruptingXmlOpen).isSome then
      return .interrupted
    match ← peekChar? with
    | none => return .eof
    | some _ => discard <| anyToken
  return .eof

private partial def pXmlBodyAndClose (closeTag : String.Slice) : CharP (XmlBody × XmlTermination) := do
  let fenced? ← option? do
    ws
    let (info, code, closed) ← pFenceCore
    if !closed then throwUnexpected
    ws
    pXmlCloseTag closeTag
    return XmlBody.fenced info code.trimAscii
  match fenced? with
  | some b => return (b, .closed)
  | none =>
    let (term, sl) ← captureSlice (scanXmlRawBody closeTag)
    if term == .closed then
      pXmlCloseTag closeTag
    return (.raw sl.trimAscii, term)

def pXmlBlockTok : CharP ResponseToken := do
  let ((kind, body, term), raw, st, en) ← withSpanSliceCap (first [
    do
      let attrsRaw ← pXmlOpenHeader "EXECUTE".toSlice
      let (body, term) ← pXmlBodyAndClose "</EXECUTE>".toSlice
      return (XmlBlockKind.execute attrsRaw, body, term),
    do
      let pathRaw ← pXmlOpenHeader "WRITE".toSlice
      let path := pathRaw.trimAscii
      if path.isEmpty || path.any Char.isWhitespace then throwUnexpected
      let (body, term) ← pXmlBodyAndClose "</WRITE>".toSlice
      return (XmlBlockKind.write path, body, term),
    do
      let attrsRaw ← pXmlOpenHeader "CodeBlock".toSlice
      let (body, term) ← pXmlBodyAndClose "</CodeBlock>".toSlice
      return (XmlBlockKind.codeBlock attrsRaw, body, term)
  ])
  return .xmlBlock kind body term raw { startByte := st, stopByte := en }

def pEscapedBlockToks : CharP (List ResponseToken) := do
  discard <| stringCISlice "<escape>".toSlice
  ws
  let toks ← first [
    (do let t ← pXmlBlockTok; return [t]),
    (do let t ← pSimpleXmlDirectiveTok; return [t]),
    (do
      let dTok ← pLineStartDirectiveTok
      ws
      match ← option? pFenceTok with
      | some fTok => return [dTok, fTok]
      | none => return [dTok])
  ]
  ws
  discard <| stringCISlice "</escape>".toSlice
  return toks

end AiResponseParser.Lexer
