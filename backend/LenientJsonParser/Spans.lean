module

@[expose] public section

namespace LenientJsonParser

structure JsonSpan where
  startByte : Nat
  stopByte : Nat
  text : String
  deriving Repr, BEq

private def scanBalancedBrackets? (s : String) (startPos : s.Pos) :
    Option { endPos : s.Pos // startPos < endPos } :=
  if h0 : startPos ≠ s.endPos then
    let opener := startPos.get h0
    let closer := match opener with
      | '{' => '}'
      | '[' => ']'
      | _ => ')'
    let rec loop (pos : s.Pos) (hLt : startPos < pos) (depth : Nat)
        (quote : Option Char) (escaped : Bool) :
        Option { endPos : s.Pos // startPos < endPos } :=
      if depth == 0 then some ⟨pos, hLt⟩
      else if h : pos ≠ s.endPos then
        let ch := pos.get h
        let nextPos := pos.next h
        let hNextLt : startPos < nextPos :=
          String.Pos.lt_trans hLt String.Pos.lt_next
        match quote with
        | some q =>
          if escaped then
            loop nextPos hNextLt depth quote false
          else if ch == '\\' then
            loop nextPos hNextLt depth quote true
          else if ch == q then
            loop nextPos hNextLt depth none false
          else
            loop nextPos hNextLt depth quote false
        | none =>
          if ch == '"' || ch == '\'' then
            loop nextPos hNextLt depth (some ch) false
          else if ch == opener then
            loop nextPos hNextLt (depth + 1) none false
          else if ch == closer then
            loop nextPos hNextLt (depth - 1) none false
          else
            loop nextPos hNextLt depth none false
      else
        none
    termination_by pos
    loop (startPos.next h0) String.Pos.lt_next 1 none false
  else
    none

def jsonBlockSpans (text : String) : List JsonSpan :=
  let rec go (pos : text.Pos) (acc : Array JsonSpan) : Array JsonSpan :=
    if h : pos ≠ text.endPos then
      let c := pos.get h
      if c == '{' || c == '[' then
        match scanBalancedBrackets? text pos with
        | some ⟨endPos, hLt⟩ =>
          let hle : pos ≤ endPos := String.Pos.le_of_lt hLt
          let sl := String.Slice.mk text pos endPos hle
          let sp : JsonSpan := {
            startByte := pos.offset.byteIdx
            stopByte := endPos.offset.byteIdx
            text := sl.copy
          }
          go endPos (acc.push sp)
        | none =>
          go (pos.next h) acc
      else
        go (pos.next h) acc
    else
      acc
  termination_by pos
  (go text.startPos (#[]).markLinear).toList

def jsonBlocks (text : String) : List String :=
  (jsonBlockSpans text).map (·.text)

end LenientJsonParser
