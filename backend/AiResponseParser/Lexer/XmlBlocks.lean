import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.Lexer.Attrs
import LeanServerParserModel.Lexer.Fences
import LeanServerParserModel.Lexer.Directives
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.Lexer

open ParseIt
open ParseIt.Char
open LeanServerParserModel
open LeanServerParserModel.ParseItExtra

private def pXmlOpenHeader (tagName : String) : CharP String := do
  discard <| char '<'
  discard <| stringCI tagName
  match ← peekChar? with
  | some '>' => discard <| anyToken; return ""
  | some c =>
    if isWsChar c then
      let attrs ← takeWhileChar (· != '>')
      discard <| char '>'
      return attrs
    else throwUnexpected
  | none => throwUnexpected

private def pInterruptingXmlOpen : CharP Unit := lookAhead do
  first [
    discard <| pXmlOpenHeader "EXECUTE",
    discard <| pXmlOpenHeader "WRITE",
    discard <| pXmlOpenHeader "CodeBlock"
  ]

private def pXmlCloseTag (tagName : String) : CharP Unit :=
  discard <| stringCI s!"</{tagName}>"

private partial def pXmlBodyAndClose (tagName : String) : CharP (XmlBody × XmlTermination) := do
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
      match ← peekChar? with
      | none => return (.raw (trimStr acc), .eof)
      | some c =>
        discard <| anyToken
        acc := acc.push c
    return (.raw (trimStr acc), .eof)

def pXmlBlockTok : CharP ResponseToken := do
  let ((kind, body, term), raw, st, en) ← withSpanCap (first [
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
  return .xmlBlock kind body term raw { startByte := st, stopByte := en }

def pEscapedBlockToks : CharP (List ResponseToken) := do
  discard <| stringCI "<escape>"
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
  discard <| stringCI "</escape>"
  return toks

end LeanServerParserModel.Lexer
