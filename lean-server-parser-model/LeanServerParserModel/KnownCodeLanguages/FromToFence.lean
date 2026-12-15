import LeanServerParserModel.KnownCodeLanguages.Types
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.KnownCodeLanguages

open LeanServerParserModel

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

end LeanServerParserModel.KnownCodeLanguages
