import ParseIt
import LeanServerParserModel.ParseItExtra
import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.KnownCodeLanguages.FromToFence
import LeanServerParserModel.KnownCodeLanguages.LexSpec
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open ParseIt
open ParseIt.Char
open LeanServerParserModel.ParseItExtra
open LeanServerParserModel.KnownCodeLanguages

private def skipLineComment : CharP Unit := do
  while true do
    match ← peekChar? with
    | none | some '\n' => return ()
    | some _ => discard <| anyToken

private def skipUntilStr (closer : String) : CharP Unit := do
  while true do
    match ← peekChar? with
    | none => return ()
    | some _ =>
      if (← option? (string closer)).isSome then return ()
      discard <| anyToken

private def skipQuoted (q : Char) (allowNewline allowEsc : Bool) : CharP Unit := do
  discard <| char q
  while true do
    match ← peekChar? with
    | none => return ()
    | some '\n' =>
      if allowNewline then discard <| anyToken
      else return ()
    | some '\\' =>
      if allowEsc then
        discard <| anyToken
        if (← peekChar?).isSome then discard <| anyToken
      else discard <| anyToken
    | some c =>
      discard <| anyToken
      if c == q then return ()

private def skipTripleQuoted (q : Char) : CharP Unit := do
  let delim := String.ofList [q, q, q]
  discard <| string delim
  while true do
    match ← peekChar? with
    | none => return ()
    | some '\\' =>
      discard <| anyToken
      if (← peekChar?).isSome then discard <| anyToken
    | some _ =>
      if (← option? (string delim)).isSome then return ()
      discard <| anyToken

private def skipHashRawString (pfx : String) : CharP Unit := do
  discard <| string pfx
  let mut hashes : Nat := 0
  while (← peekChar?) == some '#' do
    discard <| anyToken
    hashes := hashes + 1
  discard <| char '"'
  skipUntilStr ("\"" ++ String.ofList (List.replicate hashes '#'))

private def skipBlockComment (openSeq closeSeq : String) (nestable : Bool) : CharP Unit := do
  discard <| string openSeq
  let mut depth : Nat := 1
  while depth > 0 do
    match ← peekChar? with
    | none => return ()
    | some _ =>
      if (← option? (string closeSeq)).isSome then
        depth := depth - 1
      else if nestable && (← option? (string openSeq)).isSome then
        depth := depth + 1
      else
        discard <| anyToken

private def skipLuaLongBracket : CharP Unit := do
  discard <| char '['
  let mut eqs : Nat := 0
  while (← peekChar?) == some '=' do
    discard <| anyToken
    eqs := eqs + 1
  discard <| char '['
  skipUntilStr ("]" ++ String.ofList (List.replicate eqs '=') ++ "]")

private def skipOcamlQuotedString : CharP Unit := do
  discard <| char '{'
  let tag ← takeWhileChar (fun c => isAsciiAlpha c || isAsciiDigit c || c == '_')
  discard <| char '|'
  skipUntilStr s!"|{tag}}"

private def skipCppRawString : CharP Unit := do
  discard <| string "R\""
  let mut delim := ""
  while true do
    match ← peekChar? with
    | some '(' => discard <| anyToken; break
    | some c =>
      if isWsChar c || c == ')' || c == '\\' || delim.length > 16 then throwUnexpected
      discard <| anyToken
      delim := delim.push c
    | none => throwUnexpected
  skipUntilStr s!"){delim}\""

private def skipNixIndentedString : CharP Unit := do
  discard <| string "''"
  while true do
    match ← peekChar? with
    | none => return ()
    | some _ =>
      if (← option? (string "'''")).isSome then pure ()
      else if (← option? (string "''\\")).isSome then
        if (← peekChar?).isSome then discard <| anyToken
      else if (← option? (string "''$")).isSome then pure ()
      else if (← option? (string "''")).isSome then return ()
      else discard <| anyToken

private def skipBacktickTemplate : CharP Unit := do
  if (← option? (lookAhead (string "```"))).isSome then
    throwUnexpected
  discard <| char '`'
  while true do
    match ← peekChar? with
    | none => return ()
    | some '\\' =>
      discard <| anyToken
      if (← peekChar?).isSome then discard <| anyToken
    | some '`' =>
      discard <| anyToken
      return ()
    | some _ => discard <| anyToken

private def parseHeredocHeader : CharP (String × Bool) := do
  discard <| string "<<"
  let stripTabs := (← option? (char '-')).isSome
  hws
  let quoteOpt ← option? (tokenFilter (fun c => c == '\'' || c == '"'))
  let tag ← takeWhileChar (fun c => isAsciiAlnum c || c == '_' || c == '-')
  if tag.isEmpty then throwUnexpected
  match quoteOpt with
  | some q => discard <| char q
  | none => pure ()
  return (tag, stripTabs)

private def skipHeredocBody (tag : String) (stripTabs : Bool) : CharP Unit := do
  skipLineComment
  discard <| optional (char '\n')
  while true do
    if (← peekChar?).isNone then return ()
    if stripTabs then discard <| dropMany (char '\t')
    let matched ← option? do
      discard <| string tag
      match ← peekChar? with
      | none | some '\n' => pure ()
      | _ => throwUnexpected
    if matched.isSome then return ()
    skipLineComment
    discard <| optional (char '\n')

private def tryClosingFenceAtLineStart : CharP String := do
  let (_, sl) ← captureSlice do
    hws
    discard <| string "```"
    discard <| dropMany (char '`')
  let ok ← option? <| lookAhead do
    hws
    match ← peekChar? with
    | none | some '\n' | some '<' => pure ()
    | some _ => throwUnexpected
  match ok with
  | some _ => return sl.copy
  | none => throwUnexpected

private partial def skipLangConstruct (spec : MultilineLexSpec) (atLineStart : Bool) : CharP (Option (String × Bool)) := do
  for pfx in spec.lineComments do
    if (← option? (string pfx)).isSome then
      skipLineComment
      return none
  for (op, cl, nest) in spec.blockComments do
    if (← option? (lookAhead (string op))).isSome then
      skipBlockComment op cl nest
      return none
  for pfx in spec.hashRawStringPrefixes do
    if (← option? (lookAhead (string pfx *> dropMany (char '#') *> char '"'))).isSome then
      skipHashRawString pfx
      return none
  if spec.cppRawStrings then
    if (← option? skipCppRawString).isSome then return none
  if spec.luaLongBrackets then
    if (← option? skipLuaLongBracket).isSome then return none
  if spec.ocamlQuotedStrings then
    if (← option? skipOcamlQuotedString).isSome then return none
  if spec.nixIndentedStrings then
    if (← option? (lookAhead (string "''"))).isSome then
      skipNixIndentedString
      return none
  if spec.tripleDoubleQuote then
    let matched ← option? do
      if !spec.tripleQuotePrefixes.isEmpty then
        discard <| optional (tokenFilter (fun c => spec.tripleQuotePrefixes.contains c))
        discard <| optional (tokenFilter (fun c => spec.tripleQuotePrefixes.contains c))
      discard <| lookAhead (string "\"\"\"")
    if matched.isSome then
      skipTripleQuoted '"'
      return none
  if spec.tripleSingleQuote then
    let matched ← option? do
      if !spec.tripleQuotePrefixes.isEmpty then
        discard <| optional (tokenFilter (fun c => spec.tripleQuotePrefixes.contains c))
        discard <| optional (tokenFilter (fun c => spec.tripleQuotePrefixes.contains c))
      discard <| lookAhead (string "'''")
    if matched.isSome then
      skipTripleQuoted '\''
      return none
  if spec.heredocs then
    match ← option? parseHeredocHeader with
    | some (tag, stripTabs) => return some (tag, stripTabs)
    | none => pure ()
  if spec.backtickTemplate then
    if (← option? skipBacktickTemplate).isSome then return none
  match ← peekChar? with
  | some '"' =>
    skipQuoted '"' spec.multilineDoubleQuote true
    return none
  | some '\'' =>
    if spec.multilineSingleQuote then
      skipQuoted '\'' true false
      return none
    else if atLineStart then
      discard <| anyToken
      return none
    else
      skipQuoted '\'' false true
      return none
  | _ =>
    discard <| anyToken
    return none

partial def parseFenceBodyWithSpec (spec : MultilineLexSpec) : CharP (String × Bool) := do
  let mut atLineStart := true
  let mut body := ""
  let mut pendingHeredocs : List (String × Bool) := []
  while true do
    if atLineStart then
      if !pendingHeredocs.isEmpty then
        for (tag, stripTabs) in pendingHeredocs do
          let (_, sl) ← captureSlice (skipHeredocBody tag stripTabs)
          body := body ++ sl.copy
        pendingHeredocs := []
      if (← option? tryClosingFenceAtLineStart).isSome then
        let trimmedBody := if body.endsWith "\n" then (body.dropEnd 1).toString else body
        return (trimmedBody, true)
    match ← peekChar? with
    | none => return (body, false)
    | some '\n' =>
      discard <| anyToken
      body := body.push '\n'
      atLineStart := true
    | some _ =>
      let (hd?, sl) ← captureSlice (skipLangConstruct spec atLineStart)
      body := body ++ sl.copy
      if let some hd := hd? then
        pendingHeredocs := pendingHeredocs ++ [hd]
      atLineStart := false
  return (body, false)

def wrapFenceForRoundtrip (lang : KnownCodeLang) (code : String) (tickCount : Nat := 3) : String :=
  let ticks := String.ofList (List.replicate (max 3 tickCount) '`')
  s!"{ticks}{lang.toFenceTag}\n{code}\n{ticks}"

end LeanServerParserModel
