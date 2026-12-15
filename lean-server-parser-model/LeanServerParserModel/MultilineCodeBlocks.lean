import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open LeanServerParserModel.KnownCodeLanguages

/-- Lexing rules for constructs inside a fenced block that may legitimately contain ` ``` `. -/
structure MultilineLexSpec where
  /-- Python / TOML / Java / Scala / Kotlin / Swift `"""..."""` and/or `'''...'''`. -/
  tripleDoubleQuote : Bool := false
  tripleSingleQuote : Bool := false
  /-- Optional single-char prefixes before triple quotes (e.g. Python `r`, `f`, `b`, `u`). -/
  tripleQuotePrefixes : List Char := []
  /-- Whether `"..."` spans newlines (e.g. Lean, Rust, Bash, OCaml; false for Python/JS/JSON). -/
  multilineDoubleQuote : Bool := false
  /-- Whether `'...'` spans newlines (e.g. Bash, SQL). -/
  multilineSingleQuote : Bool := false
  /-- Backtick template/raw strings `` `...` `` (JS/TS/Bun/Node/Go). -/
  backtickTemplate : Bool := false
  /-- Hash-delimited raw strings: `r"..."`, `r#"..."#`, `r##"..."##` (Lean, Rust). -/
  hashRawStringPrefixes : List String := []
  /-- Lua long brackets `[[...]]`, `[=[...]=]`. -/
  luaLongBrackets : Bool := false
  /-- OCaml quoted strings `{|...|}`, `{tag|...|tag}`. -/
  ocamlQuotedStrings : Bool := false
  /-- C++ raw strings `R"delim(...)delim"`. -/
  cppRawStrings : Bool := false
  /-- Nix indented strings `''...''`. -/
  nixIndentedStrings : Bool := false
  /-- Shell/Perl/Ruby heredocs `<<EOF` / `<<'EOF'` / `<<-EOF`. -/
  heredocs : Bool := false
  /-- Block comments `(open, close, nestable)`. -/
  blockComments : List (String × String × Bool) := []
  /-- Single-line comment prefixes (prevent quotes in comments from opening multiline strings). -/
  lineComments : List String := []
  /-- Doc fences (`md`, `markdown`, `html`, `xml`) where `<EXECUTE>` / `<escape>` are ignored. -/
  isDocFence : Bool := false
  deriving Repr, BEq, Inhabited

def KnownCodeLang.fromFenceTag? (raw : String) : Option KnownCodeLang :=
  match toLowerAscii (trimStr raw) with
  | "python" | "py" | "python3" => some .python
  | "bash" => some .bash
  | "sh" => some .sh
  | "zsh" | "shell" => some .zsh
  | "js" | "javascript" => some .javascript
  | "ts" | "typescript" => some .typescript
  | "jsx" => some .jsx
  | "tsx" => some .tsx
  | "bun" => some .bun
  | "node" | "nodejs" => some .node
  | "lean" | "lean4" => some .lean
  | "rs" | "rust" => some .rust
  | "c" => some .c
  | "cpp" | "c++" | "cc" | "cxx" | "hpp" => some .cpp
  | "go" | "golang" => some .go
  | "java" => some .java
  | "kt" | "kotlin" => some .kotlin
  | "scala" => some .scala
  | "swift" => some .swift
  | "zig" => some .zig
  | "hs" | "haskell" => some .haskell
  | "ml" | "ocaml" => some .ocaml
  | "lua" => some .lua
  | "nix" => some .nix
  | "rb" | "ruby" => some .ruby
  | "pl" | "perl" => some .perl
  | "php" => some .php
  | "ex" | "exs" | "elixir" => some .elixir
  | "sql" => some .sql
  | "json" | "jsonc" => some .json
  | "toml" => some .toml
  | "yaml" | "yml" => some .yaml
  | "md" | "markdown" => some .markdown
  | "html" => some .html
  | "xml" => some .xml
  | "css" => some .css
  | "txt" | "text" | "plaintext" => some .text
  | _ => none

def KnownCodeLang.toFenceTag : KnownCodeLang → String
  | .python => "python"
  | .bash => "bash"
  | .sh => "sh"
  | .zsh => "zsh"
  | .javascript => "javascript"
  | .typescript => "typescript"
  | .jsx => "jsx"
  | .tsx => "tsx"
  | .bun => "bun"
  | .node => "node"
  | .lean => "lean"
  | .rust => "rust"
  | .c => "c"
  | .cpp => "cpp"
  | .go => "go"
  | .java => "java"
  | .kotlin => "kotlin"
  | .scala => "scala"
  | .swift => "swift"
  | .zig => "zig"
  | .haskell => "haskell"
  | .ocaml => "ocaml"
  | .lua => "lua"
  | .nix => "nix"
  | .ruby => "ruby"
  | .perl => "perl"
  | .php => "php"
  | .elixir => "elixir"
  | .sql => "sql"
  | .json => "json"
  | .toml => "toml"
  | .yaml => "yaml"
  | .markdown => "markdown"
  | .html => "html"
  | .xml => "xml"
  | .css => "css"
  | .text => "text"

def KnownCodeLang.lexSpec : KnownCodeLang → MultilineLexSpec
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

/-- Active delimiter state while scanning inside a fenced code block. -/
inductive FenceScanState where
  | normal
  | lineComment
  | singleLineQuote (q : Char)
  | multilineQuote (q : Char) (escapedSupport : Bool)
  | tripleQuote (q : Char)
  | hashRawString (numHashes : Nat)
  | backtickTemplate
  | blockComment (openSeq closeSeq : String) (nestable : Bool) (depth : Nat)
  | longBracket (numEq : Nat)
  | cppRawString (delim : String)
  | nixIndented
  | heredoc (tag : String) (stripTabs : Bool)
  deriving Repr, BEq, Inhabited

/-- Quickcheck-like property target: wrapping `code` in a fence for `lang` and running
    the fence parser must return `code` verbatim whenever `code` contains valid multiline
    strings/comments (including embedded ` ``` `) and no unescaped top-level fence line. -/
def wrapFenceForRoundtrip (lang : KnownCodeLang) (code : String) (tickCount : Nat := 3) : String :=
  let ticks := String.ofList (List.replicate (max 3 tickCount) '`')
  s!"{ticks}{lang.toFenceTag}\n{code}\n{ticks}"

end LeanServerParserModel
