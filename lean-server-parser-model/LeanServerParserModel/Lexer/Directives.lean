import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.Lexer

open ParseIt
open ParseIt.Char
open LeanServerParserModel
open LeanServerParserModel.ParseItExtra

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

private def pValidWritePath : CharP String := do
  let acc ← takeWhileChar (fun c => !isWsChar c && c != '`' && c != '\'' && c != '"')
  let cleaned := stripMatchingQuotesOrBackticks acc
  if cleaned.isEmpty || cleaned == "." || cleaned == ".." ||
     startsWithCI cleaned "http://" || startsWithCI cleaned "https://" then
    throwUnexpected
  return cleaned

private def pWriteFollowedByFenceLookahead : CharP Unit := lookAhead do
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

def pWriteDirective : CharP Directive := do
  discard <| string "WRITE"
  discard <| tokenFilter isSpaceOrTab
  hws
  discard <| optional (do discard <| string "TO"; discard <| tokenFilter isSpaceOrTab; hws)
  let path ← pValidWritePath
  pWriteFollowedByFenceLookahead
  return .write path

def pWriteDirectiveTok : CharP ResponseToken := do
  let (d, raw, st, en) ← withSpanCap pWriteDirective
  return .directive d raw { startByte := st, stopByte := en }

private def pEolOrEof : CharP Unit := do
  hws
  match ← peekChar? with
  | none | some '\n' => pure ()
  | _ => throwUnexpected

def pLineStartDirective : CharP Directive :=
  first [
    do
      discard <| string "IGNORE_PREV"
      pEolOrEof
      return .ignorePrev,
    do
      discard <| string "EXECUTE(timeout="
      let tv ← takeWhileChar (fun c => c != ')' && c != '\n')
      discard <| char ')'
      pEolOrEof
      if isValidTimeoutToken tv then return .execute (some tv) else throwUnexpected,
    do
      discard <| string "EXECUTE"
      pEolOrEof
      return .execute none,
    do
      discard <| string "CD"
      discard <| tokenFilter isSpaceOrTab
      hws
      let line ← takeLine
      let p := stripOuterQuotes line
      if p.isEmpty then throwUnexpected else return .cd p,
    do
      discard <| string "DELETE"
      discard <| tokenFilter isSpaceOrTab
      hws
      let line ← takeLine
      let p := stripMatchingQuotesOrBackticks (trimStr line)
      if p.isEmpty || p.toList.any isWsChar then throwUnexpected else return .delete p
  ]

def pLineStartDirectiveTok : CharP ResponseToken := do
  let (d, raw, st, en) ← withSpanCap pLineStartDirective
  return .directive d raw { startByte := st, stopByte := en }

private def pSingleTagDirective (tagName : String) (mk : String → Directive) : CharP Directive := do
  discard <| stringCI s!"<{tagName}>"
  let inner ← takeWhileChar (fun c => c != '\n' && c != '<')
  discard <| stringCI s!"</{tagName}>"
  let p := trimStr inner
  if p.isEmpty then throwUnexpected else return mk p

def pSimpleXmlDirectiveTok : CharP ResponseToken := do
  let (dir, raw, st, en) ← withSpanCap (first [
    pSingleTagDirective "CD" Directive.cd,
    pSingleTagDirective "DELETE" Directive.delete
  ])
  return .directive dir raw { startByte := st, stopByte := en }

end LeanServerParserModel.Lexer
