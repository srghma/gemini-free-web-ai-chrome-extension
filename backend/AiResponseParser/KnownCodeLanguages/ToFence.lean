module

public import AiResponseParser.KnownCodeLanguages.Types
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.KnownCodeLanguages

open AiResponseParser

def ExecutableByServerCodeLang.toFenceTag : ExecutableByServerCodeLang → String
  | .python => "python"
  | .bash => "bash"
  | .sh => "sh"
  | .zsh => "zsh"
  | .javascript => "javascript"
  | .typescript => "typescript"
  | .bun => "bun"
  | .node => "node"

def NonExecutableByServerCodeLang.toFenceTag : NonExecutableByServerCodeLang → String
  | .jsx => "jsx"
  | .tsx => "tsx"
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

def KnownCodeLang.toFenceTag : KnownCodeLang → String
  | .executable lang => lang.toFenceTag
  | .nonExecutable lang => lang.toFenceTag

end AiResponseParser.KnownCodeLanguages
