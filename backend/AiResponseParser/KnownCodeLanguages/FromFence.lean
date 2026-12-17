module

public import AiResponseParser.KnownCodeLanguages.Types
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.KnownCodeLanguages

open AiResponseParser

def ExecutableByServerCodeLang.fromFenceTag? (raw : String.Slice) : Option ExecutableByServerCodeLang :=
  match raw.trimAscii.copy.toLower with
  | "python" | "py" | "python3" => some .python
  | "bash" => some .bash
  | "sh" => some .sh
  | "zsh" | "shell" => some .zsh
  | "js" | "javascript" => some .javascript
  | "ts" | "typescript" => some .typescript
  | "bun" => some .bun
  | "node" | "nodejs" => some .node
  | _ => none

def NonExecutableByServerCodeLang.fromFenceTag? (raw : String.Slice) : Option NonExecutableByServerCodeLang :=
  match raw.trimAscii.copy.toLower with
  | "jsx" => some .jsx
  | "tsx" => some .tsx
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

def KnownCodeLang.fromFenceTag? (raw : String.Slice) : Option KnownCodeLang :=
  match ExecutableByServerCodeLang.fromFenceTag? raw with
  | some lang => some (.executable lang)
  | none => (NonExecutableByServerCodeLang.fromFenceTag? raw).map .nonExecutable

end AiResponseParser.KnownCodeLanguages
