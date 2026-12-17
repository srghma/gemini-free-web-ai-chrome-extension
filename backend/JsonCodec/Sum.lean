module

public import JsonCodec.Basic

@[expose] public section

namespace JsonCodec

open Lean

def enumSum {α : Type} (parse : String → Option α) (print : α → String) : JsonCodec α :=
  Codec.codec'
    (fun j => do
      let s ← string.decode j
      match parse s with
      | some a => .ok a
      | none => .error (.unexpectedValue j))
    (fun a => .str (print a))

def taggedSum {tag α : Type} (name : String)
    (printTag : tag → String) (parseTag : String → Option tag)
    (decByTag : tag → Sum α (Json → Except JsonDecodeError α))
    (encTagVal : α → tag × Option Json) : JsonCodec α :=
  Codec.codec'
    (fun j => mapDecodeErr (.named name) do
      let obj ← jobject.decode j
      let tag ← (prop "tag" string).decode obj
      match parseTag tag with
      | none => .error (.atKey "tag" (.unexpectedValue (.str tag)))
      | some t =>
        match decByTag t with
        | .inl a => .ok a
        | .inr decoder =>
          let value ← (prop "value" json).decode obj
          mapDecodeErr (.atKey "value") (decoder value))
    (fun a =>
      let (tag, val?) := encTagVal a
      let entries := match val? with
        | some v => [("tag", .str (printTag tag)), ("value", v)]
        | none => [("tag", .str (printTag tag))]
      Json.mkObj entries)

inductive SumEncoding where
  | nested (unwrapSingleArguments : Bool := false) (mapTag : String → String := id)
  | tagged
      (tagKey : String := "tag")
      (valuesKey : String := "values")
      (omitEmptyArguments : Bool := false)
      (unwrapSingleArguments : Bool := false)
      (mapTag : String → String := id)

def defaultSumEncoding : SumEncoding :=
  .tagged

def encodeSumCase (encoding : SumEncoding) (rawTag : String) (jsons : Array Json) : Json :=
  match encoding with
  | .nested unwrapSingle mapTag =>
    let tag := mapTag rawTag
    let val := match jsons with
      | #[] => .arr #[]
      | #[j] => if unwrapSingle then j else .arr #[j]
      | many => .arr many
    Json.mkObj [(tag, val)]
  | .tagged tagKey valuesKey omitEmpty unwrapSingle mapTag =>
    let tag := mapTag rawTag
    let tagEntry := (tagKey, .str tag)
    match jsons with
    | #[] =>
      if omitEmpty then Json.mkObj [tagEntry]
      else Json.mkObj [tagEntry, (valuesKey, .arr #[])]
    | #[j] =>
      let v := if unwrapSingle then j else .arr #[j]
      Json.mkObj [tagEntry, (valuesKey, v)]
    | many =>
      Json.mkObj [tagEntry, (valuesKey, .arr many)]

end JsonCodec
