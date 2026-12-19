module

public import NonEmpty.String.Basic
public import AiResponseParser.ValidFilePath
public import AiResponseParser.ValidMinutesDuration

@[expose] public section

namespace AiResponseParser

open NonEmpty.String

/-- Native `ailib` tool commands (kept in sync with `~/.dotfiles/python/ailib/**/*.py`). -/
inductive AilibCommand where
  -- Files
  | showLines (path : ValidFilePath) (fromLine : Nat) (toLine : Nat) (numbered : Bool := false)
  | showMatch (path : ValidFilePath) (pattern : NonEmptyString) (before : Nat := 2) (after : Nat := 10) (regex : Bool := false) (numbered : Bool := false)
  | findLines (path : ValidFilePath) (pattern : NonEmptyString) (regex : Bool := false)
  | findLine (path : ValidFilePath) (pattern : NonEmptyString) (regex : Bool := false) (unique : Bool := true)
  | replaceLines (path : ValidFilePath) (fromLine : Nat) (toLine : Nat) (newText : String) (expectStart : Option String := none) (expectEnd : Option String := none)
  | removeLines (path : ValidFilePath) (fromLine : Nat) (toLine : Nat) (expectStart : Option String := none) (expectEnd : Option String := none)
  | rm (path : ValidFilePath)
  | replaceBetween (path : ValidFilePath) (startAnchor : NonEmptyString) (endAnchor : NonEmptyString) (newText : String) (inclusive : Bool := true)
  | replaceText (path : ValidFilePath) (old : NonEmptyString) (new : String) (count : Nat := 1)
  | ensureText (path : ValidFilePath) (old : NonEmptyString) (new : String) (count : Nat := 1)
  | replaceRegex (path : ValidFilePath) (pattern : NonEmptyString) (repl : String) (count : Nat := 1)
  | insertBefore (path : ValidFilePath) (anchor : NonEmptyString) (text : NonEmptyString)
  | insertAfter (path : ValidFilePath) (anchor : NonEmptyString) (text : NonEmptyString)
  | writeNewFile (path : ValidFilePath) (content : String) (skipIfExists : Bool := false)
  -- Commands / Search / Git / Rust
  | run (cmd : NonEmptyString) (timeout : ValidMinutesDuration) (tail : Nat := 30) (check : Bool := false) (stripAnsi : Bool := true) (quiet : Bool := false)
  | git (args : List String) (tail : Nat := 30) (check : Bool := false) (rtk : Option Bool := none) (quiet : Bool := false)
  | gitBranch
  | gitRev (ref : NonEmptyString)
  | gitIsClean
  | gitIsAncestor (ancestor : NonEmptyString) (descendant : NonEmptyString)
  | rg (args : List String) (tail : Nat := 30) (check : Bool := false)
  | fd (args : List String) (tail : Nat := 30) (check : Bool := false)
  | gh (args : List String) (tail : Nat := 30) (check : Bool := false) (rtk : Option Bool := none) (jsonOut : Bool := false)
  | cargoTest (packages : List String := []) (extra : List String := [])
  | cargoBuild (release : Bool := true) (packages : List String := []) (extra : List String := [])
  | cargoCheck (packages : List String := []) (extra : List String := [])
  | cargoClippy (packages : List String := []) (extra : List String := [])
  | rustfmtCheck (paths : List ValidFilePath := [])
  | patchelfGui (binary : ValidFilePath)
  -- Lean 4
  | leanBeamEnsure (root : ValidFilePath) (timeoutSec : Nat)
  | leanBeamStop (root : ValidFilePath)
  | leanBeam (args : List String) (root : ValidFilePath) (tail : Nat := 40) (check : Bool := false)
  | leanLsp (tool : Option NonEmptyString := none) (argumentsJson : Option String := none) (root : ValidFilePath) (timeoutSec : Nat)
  -- Groq
  | groqChat (prompt : NonEmptyString) (model : Option NonEmptyString := none) (maxTokens : Nat := 4096)
  | groqAgent (task : NonEmptyString) (model : Option NonEmptyString := none) (cwd : Option ValidFilePath := none) (maxSteps : Nat := 20) (commandTimeoutSec : Nat)
  deriving Repr, BEq, Hashable

end AiResponseParser
