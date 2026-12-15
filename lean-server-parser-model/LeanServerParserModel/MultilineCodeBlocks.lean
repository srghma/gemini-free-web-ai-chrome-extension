import ParseIt
import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.KnownCodeLanguages.FromToFence
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open ParseIt
open ParseIt.Char
open LeanServerParserModel.KnownCodeLanguages

abbrev FenceP (α : Type) := Parser (Error.Basic CharIterator) CharIterator Char α

instance {α : Type} : Inhabited (FenceP α) := ⟨throwUnexpected⟩

/-- Lexing rules for constructs inside a fenced block that may legitimately contain ` ``` `. -/
structure MultilineLexSpec where
  tripleDoubleQuote : Bool := false
  tripleSingleQuote : Bool := false
  tripleQuotePrefixes : List Char := []
  multilineDoubleQuote : Bool := false
  multilineSingleQuote : Bool := false
  backtickTemplate : Bool := false
  hashRawStringPrefixes : List String := []
  luaLongBrackets : Bool := false
  ocamlQuotedStrings : Bool := false
  cppRawStrings : Bool := false
  nixIndentedStrings : Bool := false
  heredocs : Bool := false
  blockComments : List (String × String × Bool) := []
  lineComments : List String := []
  isDocFence : Bool := false
  deriving Repr, BEq, Inhabited

def KnownCodeLanguages.KnownCodeLang.lexSpec : KnownCodeLang → MultilineLexSpec
  | .python =>
    { tripleDoubleQuote := true
      tripleSingleQuote := true
      tripleQuotePrefixes := ['r', 'R', 'f', 'F', 'b', 'B', 'u', 'U']
      lineComments := ["#"] }
  | .bash | .sh | .zsh =>
    { multilineDoubleQuote := true
      multilineSingleQuote := true
      heredocs := true
      lineComments := ["#"] }
  | .lean =>
    { multilineDoubleQuote := true
      hashRawStringPrefixes := ["r"]
      blockComments := [("/-", "-/", true)]
      lineComments := ["--"] }
  | .rust =>
    { multilineDoubleQuote := true
      hashRawStringPrefixes := ["r", "br", "cr"]
      blockComments := [("/*", "*/", true)]
      lineComments := ["//"] }
  | .javascript | .typescript | .jsx | .tsx | .bun | .node =>
    { backtickTemplate := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }
  | .cpp =>
    { cppRawStrings := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }
  | .c | .css =>
    { blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }
  | .go =>
    { backtickTemplate := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }
  | .java | .kotlin | .scala | .swift =>
    { tripleDoubleQuote := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }
  | .haskell =>
    { multilineDoubleQuote := true
      blockComments := [("{-", "-}", true)]
      lineComments := ["--"] }
  | .ocaml =>
    { multilineDoubleQuote := true
      ocamlQuotedStrings := true
      blockComments := [("(*", "*)", true)] }
  | .lua =>
    { luaLongBrackets := true
      blockComments := [("--[[", "]]", false)]
      lineComments := ["--"] }
  | .nix =>
    { nixIndentedStrings := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["#"] }
  | .ruby | .perl =>
    { multilineDoubleQuote := true
      multilineSingleQuote := true
      heredocs := true
      lineComments := ["#"] }
  | .elixir =>
    { tripleDoubleQuote := true
      tripleSingleQuote := true
      lineComments := ["#"] }
  | .sql =>
    { multilineSingleQuote := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["--"] }
  | .toml =>
    { tripleDoubleQuote := true
      tripleSingleQuote := true
      lineComments := ["#"] }
  | .php =>
    { multilineDoubleQuote := true
      multilineSingleQuote := true
      heredocs := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//", "#"] }
  | .zig =>
    { lineComments := ["//"] }
  | .markdown | .html | .xml =>
    { isDocFence := true }
  | .json | .yaml | .text => {}

private def peekF : FenceP (Option Char) :=
  option? (lookAhead anyToken)

private def skipLineComment : FenceP Unit := do
  while true do
    match ← peekF with
    | none => return ()
    | some '\n' => return ()
    | some _ => discard <| anyToken

private def skipQuoted (q : Char) (allowNewline allowEsc : Bool) : FenceP Unit := do
  discard <| char q
  while true do
    match ← peekF with
    | none => return ()
    | some '\n' =>
      if allowNewline then discard <| anyToken
      else return ()
    | some '\\' =>
      if allowEsc then
        discard <| anyToken
        if (← peekF).isSome then discard <| anyToken
      else discard <| anyToken
    | some c =>
      discard <| anyToken
      if c == q then return ()

private def skipTripleQuoted (q : Char) : FenceP Unit := do
  let delim := String.ofList [q, q, q]
  discard <| string delim
  while true do
    match ← peekF with
    | none => return ()
    | some '\\' =>
      discard <| anyToken
      if (← peekF).isSome then discard <| anyToken
    | some _ =>
      if (← option? (string delim)).isSome then
        return ()
      discard <| anyToken

private def skipHashRawString (pfx : String) : FenceP Unit := do
  discard <| string pfx
  let mut hashes : Nat := 0
  while (← peekF) == some '#' do
    discard <| anyToken
    hashes := hashes + 1
  discard <| char '"'
  let closer := "\"" ++ String.ofList (List.replicate hashes '#')
  while true do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string closer)).isSome then
        return ()
      discard <| anyToken

private def skipBlockComment (openSeq closeSeq : String) (nestable : Bool) : FenceP Unit := do
  discard <| string openSeq
  let mut depth : Nat := 1
  while depth > 0 do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string closeSeq)).isSome then
        depth := depth - 1
      else if nestable && (← option? (string openSeq)).isSome then
        depth := depth + 1
      else
        discard <| anyToken

private def skipLuaLongBracket : FenceP Unit := do
  discard <| char '['
  let mut eqs : Nat := 0
  while (← peekF) == some '=' do
    discard <| anyToken
    eqs := eqs + 1
  discard <| char '['
  let closer := "]" ++ String.ofList (List.replicate eqs '=') ++ "]"
  while true do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string closer)).isSome then return ()
      discard <| anyToken

private def skipOcamlQuotedString : FenceP Unit := do
  discard <| char '{'
  let mut tag := ""
  while true do
    match ← peekF with
    | some c =>
      if isAsciiAlpha c || isAsciiDigit c || c == '_' then
        discard <| anyToken
        tag := tag.push c
      else break
    | none => throwUnexpected
  discard <| char '|'
  let closer := s!"|{tag}}"
  while true do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string closer)).isSome then return ()
      discard <| anyToken

private def skipCppRawString : FenceP Unit := do
  discard <| string "R\""
  let mut delim := ""
  while true do
    match ← peekF with
    | some '(' => discard <| anyToken; break
    | some c =>
      if isWsChar c || c == ')' || c == '\\' || delim.length > 16 then throwUnexpected
      discard <| anyToken
      delim := delim.push c
    | none => throwUnexpected
  let closer := s!"){delim}\""
  while true do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string closer)).isSome then return ()
      discard <| anyToken

private def skipNixIndentedString : FenceP Unit := do
  discard <| string "''"
  while true do
    match ← peekF with
    | none => return ()
    | some _ =>
      if (← option? (string "'''")).isSome then pure ()
      else if (← option? (string "''\\")).isSome then
        if (← peekF).isSome then discard <| anyToken
      else if (← option? (string "''$")).isSome then pure ()
      else if (← option? (string "''")).isSome then return ()
      else discard <| anyToken

private def skipBacktickTemplate : FenceP Unit := do
  -- Do not confuse 3+ backticks (` ``` `) with a single-backtick template literal.
  if (← option? (lookAhead (string "```"))).isSome then
    throwUnexpected
  discard <| char '`'
  while true do
    match ← peekF with
    | none => return ()
    | some '\\' =>
      discard <| anyToken
      if (← peekF).isSome then discard <| anyToken
    | some '`' =>
      discard <| anyToken
      return ()
    | some _ => discard <| anyToken

private def parseHeredocHeader : FenceP (String × Bool) := do
  discard <| string "<<"
  let stripTabs := (← option? (char '-')).isSome
  discard <| dropMany (tokenFilter isSpaceOrTab)
  let quoteOpt ← option? (tokenFilter (fun c => c == '\'' || c == '"'))
  let mut tag := ""
  while true do
    match ← peekF with
    | some c =>
      if isAsciiAlnum c || c == '_' || c == '-' then
        discard <| anyToken
        tag := tag.push c
      else break
    | none => break
  if tag.isEmpty then throwUnexpected
  match quoteOpt with
  | some q => discard <| char q
  | none => pure ()
  return (tag, stripTabs)

private def skipHeredocBody (tag : String) (stripTabs : Bool) : FenceP Unit := do
  -- Finish current command line first
  while true do
    match ← peekF with
    | none => return ()
    | some '\n' => discard <| anyToken; break
    | some _ => discard <| anyToken
  -- Read lines until one matches `tag`
  while true do
    if (← peekF).isNone then return ()
    if stripTabs then discard <| dropMany (char '\t')
    let matched ← option? do
      discard <| string tag
      match ← peekF with
      | none => pure ()
      | some '\n' => pure ()
      | _ => throwUnexpected
    if matched.isSome then
      return ()
    while true do
      match ← peekF with
      | none => return ()
      | some '\n' => discard <| anyToken; break
      | some _ => discard <| anyToken

private def tryClosingFenceAtLineStart : FenceP String := do
  let (_, sl) ← captureSlice do
    discard <| dropMany (tokenFilter isSpaceOrTab)
    discard <| string "```"
    discard <| dropMany (char '`')
  -- Allow whitespace until EOL/EOF, or immediate `<` tag (e.g. ```` ```<EXECUTE bash> ````)
  let ok ← option? <| lookAhead do
    discard <| dropMany (tokenFilter isSpaceOrTab)
    match ← peekF with
    | none => pure ()
    | some '\n' => pure ()
    | some '<' => pure ()
    | some _ => throwUnexpected
  match ok with
  | some _ => return sl.copy
  | none => throwUnexpected

private partial def skipLangConstruct (spec : MultilineLexSpec) (atLineStart : Bool) : FenceP (Option (String × Bool)) := do
  -- 1. Line comments
  for pfx in spec.lineComments do
    if (← option? (string pfx)).isSome then
      skipLineComment
      return none
  -- 2. Block comments
  for (op, cl, nest) in spec.blockComments do
    if (← option? (lookAhead (string op))).isSome then
      skipBlockComment op cl nest
      return none
  -- 3. Hash raw strings (e.g. Lean `r#"..."#`, Rust `br#"..."#`)
  for pfx in spec.hashRawStringPrefixes do
    if (← option? (lookAhead (string pfx *> dropMany (char '#') *> char '"'))).isSome then
      skipHashRawString pfx
      return none
  -- 4. C++ raw strings
  if spec.cppRawStrings then
    if (← option? skipCppRawString).isSome then
      return none
  -- 5. Lua long brackets
  if spec.luaLongBrackets then
    if (← option? skipLuaLongBracket).isSome then
      return none
  -- 6. OCaml `{|...|}`
  if spec.ocamlQuotedStrings then
    if (← option? skipOcamlQuotedString).isSome then
      return none
  -- 7. Nix `''...''`
  if spec.nixIndentedStrings then
    if (← option? (lookAhead (string "''"))).isSome then
      skipNixIndentedString
      return none
  -- 8. Triple-quoted strings (optional prefix like Python `r`, `f`, `b`)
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
  -- 9. Heredocs (`<<EOF` / `<<'EOF'`)
  if spec.heredocs then
    match ← option? parseHeredocHeader with
    | some (tag, stripTabs) => return some (tag, stripTabs)
    | none => pure ()
  -- 10. Backtick templates (`...`)
  if spec.backtickTemplate then
    if (← option? skipBacktickTemplate).isSome then
      return none
  -- 11. Normal `"` / `'` strings
  match ← peekF with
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
      -- For languages without multiline `'`, treat `'...'` as single-line unless Python/JS/etc.
      skipQuoted '\'' false true
      return none
  | _ =>
    discard <| anyToken
    return none

/-- Consume the body of a multiline fenced block up to its closing ` ```+ ` line (or EOF).
    Returns `(body, closed)`. -/
partial def parseFenceBodyWithSpec (spec : MultilineLexSpec) : FenceP (String × Bool) := do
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
        -- Trim the single `\n` right before the closing fence line, if present
        let trimmedBody := if body.endsWith "\n" then (body.dropEnd 1).toString else body
        return (trimmedBody, true)
    match ← peekF with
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
