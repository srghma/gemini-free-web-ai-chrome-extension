module

public import ParseIt
public import AiResponseParser.ParseItExtra
public import AiResponseParser.Lexer.Types
public import AiResponseParser.Lexer.Fences
public import AiResponseParser.Lexer.Directives
public import AiResponseParser.Lexer.XmlBlocks
public import AiResponseParser.Lexer.ToolCalls
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser

open ParseIt
open ParseIt.Char
open AiResponseParser.ParseItExtra
open AiResponseParser.Lexer

private def tryStructuredAtChar (c : Char) (atLineStart : Bool) : CharP (Option (List ResponseToken)) :=
  if c == '<' then
    option? (first [
      pEscapedBlockToks,
      (do let t ← pAngleToolCallsTok; return [t]),
      (do let t ← pXmlBlockTok; return [t]),
      (do let t ← pSimpleXmlDirectiveTok; return [t])
    ])
  else if c == '`' then
    option? (do let t ← pFenceTok; return [t])
  else if c == 'W' then
    option? (do let t ← pWriteDirectiveTok; return [t])
  else if atLineStart then
    if c == '{' || c == '[' then
      option? (do let t ← pBareJsonCandidateTok; return [t])
    else if c == 't' || c == 'T' then
      option? (do let t ← pToolCallsJsonTok; return [t])
    else if c == 'I' || c == 'E' || c == 'C' || c == 'D' then
      option? (do let t ← pLineStartDirectiveTok; return [t])
    else if isIdentStart c then
      option? (do let t ← pDeepseekToolSepTok; return [t])
    else
      pure none
  else if isIdentStart c then
    option? (do let t ← pDeepseekToolSepTok; return [t])
  else
    pure none

@[inline, implicit_reducible] private def isSafeInlineProseChar (c : Char) : Bool :=
  c != '\n' && c != '<' && c != '`' && c != 'W' && !c.isAlpha && c != '_'

private def flushProse
    (proseStart proseEnd : Nat)
    (proseRev : List String.Slice)
    (out : Array ResponseToken) : Array ResponseToken :=
  match proseRev with
  | [] => out
  | [sl] => out.push (.prose sl { startByte := proseStart, stopByte := proseEnd })
  | _ =>
    let merged := "".toSlice.intercalate proseRev.reverse
    out.push (.prose merged.toSlice { startByte := proseStart, stopByte := proseEnd })

private def appendProseChunk
    (proseStart : Nat)
    (proseRev : List String.Slice)
    (sl : String.Slice)
    (st en : Nat) : Nat × Nat × List String.Slice :=
  let nextStart := if proseRev.isEmpty then st else proseStart
  (nextStart, en, sl :: proseRev)

private partial def lexAllTokensGo
    (atLineStart : Bool)
    (proseStart proseEnd : Nat)
    (proseRev : List String.Slice)
    (out : Array ResponseToken) : CharP (Array ResponseToken) := do
  match ← peekChar? with
  | none => return flushProse proseStart proseEnd proseRev out
  | some c =>
    match ← tryStructuredAtChar c atLineStart with
    | some toks =>
      let flushed := flushProse proseStart proseEnd proseRev out
      let nextOut := toks.foldl Array.push flushed
      lexAllTokensGo false 0 0 [] nextOut
    | none =>
      if !atLineStart && isSafeInlineProseChar c then
        let (_, chunk, st, en) ← withSpanSliceCap (discard <| dropMany (tokenFilter isSafeInlineProseChar))
        let (ns, ne, nr) := appendProseChunk proseStart proseRev chunk st en
        lexAllTokensGo false ns ne nr out
      else if !atLineStart && c != 'W' && isIdentStart c then
        let (_, chunk, st, en) ← withSpanSliceCap (do
          discard <| anyToken
          discard <| dropMany (tokenFilter isIdentCont))
        let (ns, ne, nr) := appendProseChunk proseStart proseRev chunk st en
        lexAllTokensGo false ns ne nr out
      else
        let (_, chunk, st, en) ← withSpanSliceCap (discard <| anyToken)
        let (ns, ne, nr) := appendProseChunk proseStart proseRev chunk st en
        let nextAtLineStart :=
          if c == '\n' then true
          else if isSpaceOrTab c then atLineStart
          else false
        lexAllTokensGo nextAtLineStart ns ne nr out

private def lexAllTokensP : CharP (Array ResponseToken) :=
  lexAllTokensGo true 0 0 [] (#[]).markLinear

def scanResponseTokens (rawText : String.Slice) : List ResponseToken :=
  if rawText.isEmpty then []
  else
    let normalized := normalizeNewlines rawText
    match Parser.parseSlice lexAllTokensP normalized with
    | .ok arr => arr.toList
    | .error _ => []

/-- Used by `CommandParser` on non-doc fenced code blocks to unwrap `<EXECUTE>` or `<escape><EXECUTE>`. -/
def parseEmbeddedXmlCommand? (code : String.Slice) : Option ResponseToken :=
  let trimmed := code.trimAscii
  if trimmed.isEmpty then none
  else
    let p : CharP ResponseToken := do
      let toks ← first [pEscapedBlockToks, (do let t ← pXmlBlockTok; return [t])]
      ws
      endOfInput
      match toks with
      | [t@(.xmlBlock (.execute _) _ _ _ _)] => return t
      | _ => throwUnexpected
    match Parser.parseSlice p trimmed with
    | .ok tok => some tok
    | .error _ => none

end AiResponseParser
