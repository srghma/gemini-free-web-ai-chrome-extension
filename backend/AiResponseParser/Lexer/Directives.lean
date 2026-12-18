module

public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.StringUtils.Case
public import AiResponseParser.StringUtils.TrimSplit
public import ParseIt.Char.Basic

@[expose] public section

namespace AiResponseParser.Lexer

open ParseIt
open ParseIt.Char
open AiResponseParser
open AiResponseParser.ParseItExtra

def isValidTimeoutToken (s : String.Slice) : Bool :=
  if s.isEmpty then false
  else
    let body :=
      match s.back? with
      | some c => if (c matches 's' | 'm' | 'h' | 'd') then s.dropEnd 1 else s
      | none => s
    if body.isEmpty then false
    else
      let intPart := body.takeWhile (· != '.')
      let rest := body.dropWhile (· != '.')
      match rest.dropPrefix? "." with
      | none => !intPart.isEmpty && !intPart.any (fun (c : Char) => !c.isDigit)
      | some fracPart =>
        !intPart.isEmpty && !fracPart.isEmpty &&
        !intPart.any (fun (c : Char) => !c.isDigit) &&
        !fracPart.any (fun (c : Char) => !c.isDigit)

def pValidWritePath : CharP String.Slice := do
  let acc ← takeWhileCharSlice (fun c => !c.isWhitespace && c != '`' && c != '\'' && c != '"')
  let cleaned := stripMatchingQuotesOrBackticks acc
  if cleaned.isEmpty || cleaned == ".".toSlice || cleaned == "..".toSlice ||
     startsWithCI cleaned "http://".toSlice || startsWithCI cleaned "https://".toSlice then
    throwUnexpected
  return cleaned

def pWriteFollowedByFenceLookahead : CharP Unit := lookAhead do
  hws
  first [
    discard <| string "```",
    do
      discard <| char '\n'
      ws
      first [
        discard <| string "```",
        discard <| string "IGNORE_PREV",
        discard <| stringCISlice "<CodeBlock".toSlice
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
  let (d, raw, st, en) ← withSpanSliceCap pWriteDirective
  return .directive d raw { startByte := st, stopByte := en }

def pEolOrEof : CharP Unit := do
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
      let tv ← takeWhileCharSlice (fun c => c != ')' && c != '\n')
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
      let line ← takeLineSlice
      let p := stripOuterQuotes line
      if p.isEmpty then throwUnexpected else return .cd p,
    do
      discard <| string "DELETE"
      discard <| tokenFilter isSpaceOrTab
      hws
      let line ← takeLineSlice
      let p := stripMatchingQuotesOrBackticks line.trimAscii
      if p.isEmpty || p.any Char.isWhitespace then throwUnexpected else return .delete p
  ]

def pLineStartDirectiveTok : CharP ResponseToken := do
  let (d, raw, st, en) ← withSpanSliceCap pLineStartDirective
  return .directive d raw { startByte := st, stopByte := en }

def pSingleTagDirective (openTag closeTag : String.Slice) (mk : String.Slice → Directive) : CharP Directive := do
  discard <| stringCISlice openTag
  let inner ← takeWhileCharSlice (fun c => c != '\n' && c != '<')
  discard <| stringCISlice closeTag
  let p := inner.trimAscii
  if p.isEmpty then throwUnexpected else return mk p

def pSimpleXmlDirectiveTok : CharP ResponseToken := do
  let (dir, raw, st, en) ← withSpanSliceCap (first [
    pSingleTagDirective "<CD>".toSlice "</CD>".toSlice Directive.cd,
    pSingleTagDirective "<DELETE>".toSlice "</DELETE>".toSlice Directive.delete
  ])
  return .directive dir raw { startByte := st, stopByte := en }

end AiResponseParser.Lexer
