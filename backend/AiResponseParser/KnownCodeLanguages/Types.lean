module

@[expose] public section

namespace AiResponseParser.KnownCodeLanguages

/-- Known programming / markup / data languages recognized on fenced blocks. -/
inductive ExecutableByServerCodeLang where
  | python
  | bash
  | sh
  | zsh
  | javascript -- executed by bun
  | typescript -- executed by bun
  | bun
  | node
  deriving Repr, BEq, DecidableEq, Hashable, Inhabited, ReflBEq

-- server doesnt know how to execute them, so there will be no "Run" button on a segment with code, only "Write" button.
-- So why bother? Why not just make it part of .markdown segment? bc ai often incorrectly generates
-- ```rust
-- write("path.md", r#"
-- ```rust
-- ```
-- "#)
-- ```
-- instead of
-- ```rust
-- write("path.md", r#"
-- \```rust
-- \```
-- "#)
-- ```
-- so we want to anyway parse correctly both of these variants

inductive NonExecutableByServerCodeLang where
  | jsx
  | tsx
  | lean
  | rust
  | c
  | cpp
  | go
  | java
  | kotlin
  | scala
  | swift
  | zig
  | haskell
  | ocaml
  | lua
  | nix
  | ruby
  | perl
  | php
  | elixir
  | sql
  | json
  | toml
  | yaml
  | markdown
  | html
  | xml
  | css
  | text
  deriving Repr, BEq, DecidableEq, Hashable, Inhabited, ReflBEq

inductive KnownCodeLang where
  | executable (lang : ExecutableByServerCodeLang)
  | nonExecutable (lang : NonExecutableByServerCodeLang)
  deriving Repr, BEq, DecidableEq, Hashable, Inhabited, ReflBEq

end AiResponseParser.KnownCodeLanguages
