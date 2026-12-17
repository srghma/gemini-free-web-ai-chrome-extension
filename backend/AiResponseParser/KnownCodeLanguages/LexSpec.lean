module

public import AiResponseParser.KnownCodeLanguages.Types

@[expose] public section

namespace AiResponseParser.KnownCodeLanguages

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

def ExecutableByServerCodeLang.lexSpec : ExecutableByServerCodeLang → MultilineLexSpec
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
  | .javascript | .typescript | .bun | .node =>
    { backtickTemplate := true
      blockComments := [("/*", "*/", false)]
      lineComments := ["//"] }

def NonExecutableByServerCodeLang.lexSpec : NonExecutableByServerCodeLang → MultilineLexSpec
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
  | .jsx | .tsx | .go =>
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

def KnownCodeLang.lexSpec : KnownCodeLang → MultilineLexSpec
  | .executable lang => lang.lexSpec
  | .nonExecutable lang => lang.lexSpec

end AiResponseParser.KnownCodeLanguages
