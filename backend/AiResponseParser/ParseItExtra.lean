module

public import ParseIt
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser.ParseItExtra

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
  discard <| dropMany (tokenFilter Char.isWhitespace)

@[inline]
def charCI (c : Char) : CharP Char :=
  let lc := c.toLower
  tokenFilter (fun ch => ch.toLower == lc)

def stringCISlice (s : String.Slice) : CharP String.Slice := do
  let (_, sl) ← captureSlice (do
    for c in s.chars do
      discard <| charCI c)
  return sl

@[inline]
def takeLineSlice : CharP String.Slice := do
  let (_, sl) ← captureSlice (dropMany (tokenFilter (· != '\n')))
  return sl

@[inline]
def takeRestToEofSlice : CharP String.Slice := do
  let (_, sl) ← captureSlice (dropMany anyToken)
  return sl

@[inline]
def takeWhileCharSlice (p : Char → Bool) : CharP String.Slice := do
  let (_, sl) ← captureSlice (dropMany (tokenFilter p))
  return sl

/-- Capture both value `α` and the raw matched `String.Slice` + byte span `[startByte, stopByte)`. -/
@[inline]
def withSpanSliceCap {α : Type} (p : CharP α) : CharP (α × String.Slice × Nat × Nat) := do
  let ((val, sl), st, en) ← withSpan (captureSlice p)
  return (val, sl, st.byteIdx, en.byteIdx)

/-- Capture both value `α` and the raw matched slice `String` + byte span `[startByte, stopByte)`. -/
@[inline]
def withSpanCap {α : Type} (p : CharP α) : CharP (α × String × Nat × Nat) := do
  let (val, sl, st, en) ← withSpanSliceCap p
  return (val, sl.copy, st, en)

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

@[inline]
def balancedJsonTextSliceP : CharP String.Slice := do
  let (_, sl) ← captureSlice (balancedBracketP false)
  return sl

end AiResponseParser.ParseItExtra
