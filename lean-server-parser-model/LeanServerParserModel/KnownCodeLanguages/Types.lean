namespace LeanServerParserModel.KnownCodeLanguages

/-- Known programming / markup / data languages recognized on fenced blocks. -/
inductive KnownCodeLang where
  | python
  | bash
  | sh
  | zsh
  | javascript
  | typescript
  | jsx
  | tsx
  | bun
  | node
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
  deriving Repr, BEq, DecidableEq, Inhabited

end LeanServerParserModel.KnownCodeLanguages
