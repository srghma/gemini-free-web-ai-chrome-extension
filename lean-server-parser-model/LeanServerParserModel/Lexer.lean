import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.Lexer.Fences
import LeanServerParserModel.Lexer.Directives
import LeanServerParserModel.Lexer.XmlBlocks
import LeanServerParserModel.Lexer.ToolCalls
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open ParseIt
open ParseIt.Char
open LeanServerParserModel.ParseItExtra
open LeanServerParserModel.Lexer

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
    else if isAsciiAlpha c || c == '_' then
      option? (do let t ← pDeepseekToolSepTok; return [t])
    else
      pure none
  else if isAsciiAlpha c || c == '_' then
    -- Only DeepSeek `ident<|tool_sep|>` / `function<|tool_sep|>` can start mid-line with an identifier char.
    -- Quick lookahead for `<|` / `<｜` or matching directly avoids unnecessary work.
    option? (do let t ← pDeepseekToolSepTok; return [t])
  else
    pure none

private def isSafeInlineProseChar (c : Char) : Bool :=
  c != '\n' && c != '<' && c != '`' && c != 'W' && !isAsciiAlpha c && c != '_'

private def lexAllTokensP : CharP (Array ResponseToken) := do
  let mut out : Array ResponseToken := (#[]).markLinear
  let mut proseBuf := ""
  let mut proseStart : Nat := 0
  let mut proseEnd : Nat := 0
  let mut atLineStart := true
  while true do
    match ← peekChar? with
    | none => break
    | some c =>
      let matched? ← tryStructuredAtChar c atLineStart
      match matched? with
      | some toks =>
        if !proseBuf.isEmpty then
          out := out.push (.prose proseBuf { startByte := proseStart, stopByte := proseEnd })
          proseBuf := ""
        for t in toks do
          out := out.push t
        atLineStart := false
      | none =>
        if !atLineStart && isSafeInlineProseChar c then
          let (_, chunk, st, en) ← withSpanCap (discard <| dropMany (tokenFilter isSafeInlineProseChar))
          if proseBuf.isEmpty then proseStart := st
          proseBuf := proseBuf ++ chunk
          proseEnd := en
        else
          let (ch, st, en) ← withSpan anyToken
          if proseBuf.isEmpty then proseStart := st.byteIdx
          proseBuf := proseBuf.push ch
          proseEnd := en.byteIdx
          if ch == '\n' then atLineStart := true
          else if !isSpaceOrTab ch then atLineStart := false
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
    let p : CharP ResponseToken := do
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
