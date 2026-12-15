import ParseIt
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel.ParseItExtra

open ParseIt
open ParseIt.Char

abbrev CharP (α : Type) := Parser (Error.Basic CharIterator) CharIterator Char α

instance {α : Type} : Inhabited (CharP α) := ⟨throwUnexpected⟩

@[inline]
def peekChar? : CharP (Option Char) :=
  option? (lookAhead anyToken)

@[inline]
def atEof : CharP Bool := do
  return (← peekChar?).isNone

@[inline]
def hws : CharP Unit :=
  discard <| dropMany (tokenFilter isSpaceOrTab)

@[inline]
def ws : CharP Unit :=
  discard <| dropMany (tokenFilter isWsChar)

@[inline]
def charCI (c : Char) : CharP Char :=
  tokenFilter (fun ch => toLowerChar ch == toLowerChar c)

def stringCI (s : String) : CharP String := do
  let mut acc := ""
  for c in s.toList do
    let ch ← charCI c
    acc := acc.push ch
  return acc

def takeLine : CharP String := do
  let mut acc := ""
  while true do
    match ← peekChar? with
    | none | some '\n' => return acc
    | some c =>
      discard <| anyToken
      acc := acc.push c
  return acc

def takeRestToEof : CharP String := do
  let mut acc := ""
  while true do
    match ← peekChar? with
    | none => return acc
    | some c =>
      discard <| anyToken
      acc := acc.push c
  return acc

def takeWhileChar (p : Char → Bool) : CharP String := do
  let mut acc := ""
  while true do
    match ← peekChar? with
    | some c =>
      if p c then
        discard <| anyToken
        acc := acc.push c
      else break
    | none => break
  return acc

/-- Capture both value `α` and the raw matched slice `String` + byte span `[startByte, stopByte)`. -/
@[inline]
def withSpanCap {α : Type} (p : CharP α) : CharP (α × String × Nat × Nat) := do
  let ((val, sl), st, en) ← withSpan (captureSlice p)
  return (val, sl.copy, st.byteIdx, en.byteIdx)

/-- Match a balanced `{...}`, `[...]`, or `(...)` span, respecting `'...'` and `"..."` quotes. -/
def balancedBracketP (allowParens : Bool := true) : CharP Unit := do
  let opener ← tokenFilter (fun c => c == '{' || c == '[' || (allowParens && c == '('))
  let closer := match opener with
    | '{' => '}'
    | '[' => ']'
    | _ => ')'
  let mut depth : Nat := 1
  let mut quote : Option Char := none
  let mut escaped := false
  while depth > 0 do
    let ch ← anyToken
    match quote with
    | some q =>
      if escaped then escaped := false
      else if ch == '\\' then escaped := true
      else if ch == q then quote := none
    | none =>
      if ch == '"' || ch == '\'' then
        quote := some ch
      else if ch == opener then
        depth := depth + 1
      else if ch == closer then
        depth := depth - 1

def balancedJsonTextP : CharP String := do
  let (_, sl) ← captureSlice (balancedBracketP false)
  return sl.copy

end LeanServerParserModel.ParseItExtra
