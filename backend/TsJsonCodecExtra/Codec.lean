module

public import JsonCodec
public import TsJsonCodecExtra.Schema

@[expose] public section

namespace TsJsonCodecExtra

open Lean
open JsonCodec

structure TsJsonCodec (α : Type) where
  codec : JsonCodec.JsonCodec α
  ts : TsType

structure TsJPropCodec (valIn valOut : Type) where
  prop : JsonCodec.JPropCodec valIn valOut
  fields : List TsField

structure TsNamedCodec (α : Type) where
  decl : TsDecl
  codec : TsJsonCodec α

namespace TsJPropCodec

@[inline] def lcmap {valIn valIn' valOut : Type} (f : valIn' → valIn)
    (c : TsJPropCodec valIn valOut) : TsJPropCodec valIn' valOut :=
  { prop := Codec.lcmap f c.prop, fields := c.fields }

instance {valIn : Type} : Functor (TsJPropCodec valIn) where
  map f c := { prop := f <$> c.prop, fields := c.fields }

instance {valIn : Type} : Applicative (TsJPropCodec valIn) where
  pure x := { prop := pure x, fields := [] }
  seq cf cx :=
    let c2 := cx ()
    { prop := Seq.seq cf.prop (fun _ => c2.prop)
      fields := cf.fields ++ c2.fields }

end TsJPropCodec

infixl:105 " ~: " => TsJPropCodec.lcmap

def named {α : Type} (relFile tsName : String) (c : TsJsonCodec α) : TsNamedCodec α :=
  { decl := { relFile, tsName, body := c.ts }
    codec := { codec := c.codec, ts := .ref relFile tsName } }

@[inline] def json : TsJsonCodec Json :=
  { codec := JsonCodec.json, ts := .unknown }

@[inline] def null : TsJsonCodec Unit :=
  { codec := JsonCodec.null, ts := .null }

@[inline] def boolean : TsJsonCodec Bool :=
  { codec := JsonCodec.boolean, ts := .boolean }

@[inline] def int : TsJsonCodec Int :=
  { codec := JsonCodec.int, ts := .number }

@[inline] def nat : TsJsonCodec Nat :=
  { codec := JsonCodec.nat, ts := .number }

@[inline] def number : TsJsonCodec JsonNumber :=
  { codec := JsonCodec.number, ts := .number }

@[inline] def string : TsJsonCodec String :=
  { codec := JsonCodec.string, ts := .string }

def literalStr (expected : String) : TsJsonCodec Unit :=
  { codec := Codec.codec'
      (fun j => do
        let s ← JsonCodec.string.decode j
        if s == expected then .ok () else .error (.unexpectedValue j))
      (fun _ => .str expected)
    ts := .literal expected }

@[inline] def array {α : Type} (c : TsJsonCodec α) : TsJsonCodec (Array α) :=
  { codec := JsonCodec.array c.codec, ts := .array c.ts }

@[inline] def list {α : Type} (c : TsJsonCodec α) : TsJsonCodec (List α) :=
  { codec := JsonCodec.list c.codec, ts := .array c.ts }

/-- Encodes `none` as `null` and decodes `null` as `none`. TS type is `T | null`. -/
def nullable {α : Type} (c : TsJsonCodec α) : TsJsonCodec (Option α) :=
  { codec := Codec.codec'
      (fun j => match j with
        | .null => .ok none
        | _ => some <$> c.codec.decode j)
      (fun
        | none => .null
        | some a => Codec.encodeRaw c.codec a)
    ts := .nullable c.ts }

def enumSum {α : Type} (parse : String → Option α) (print : α → String)
    (values : List String) : TsJsonCodec α :=
  { codec := JsonCodec.enumSum parse print
    ts := .union (values.map TsType.literal) }

def dimap {α β : Type} (f : β → α) (g : α → β) (c : TsJsonCodec α) : TsJsonCodec β :=
  { codec := Codec.dimap f g c.codec, ts := c.ts }

def prismatic {α β : Type} (name : String) (preview : α → Option β) (review : β → α)
    (c : TsJsonCodec α) : TsJsonCodec β :=
  { codec := JsonCodec.prismaticCodec name preview review c.codec, ts := c.ts }

def object {α : Type} (name : String) (props : TsJPropCodec α α) : TsJsonCodec α :=
  { codec := JsonCodec.object name props.prop
    ts := .object props.fields }

def prop {α : Type} (key : String) (c : TsJsonCodec α) : TsJPropCodec α α where
  prop := JsonCodec.prop key c.codec
  fields := [{ name := key, type := c.ts, optional := false }]

/-- Required property whose value must equal `expected` literal string; omits from Lean field ctor via `pure ()` or `Unit`. -/
def propTag (key expected : String) : TsJPropCodec Unit Unit where
  prop := JsonCodec.prop key (literalStr expected).codec
  fields := [{ name := key, type := .literal expected, optional := false }]

/-- Optional object property (`key?: T`). Absent key decodes to `none`. -/
def propOptional {α : Type} (key : String) (c : TsJsonCodec α) : TsJPropCodec (Option α) (Option α) where
  prop := JsonCodec.propOptional key c.codec
  fields := [{ name := key, type := c.ts, optional := true }]

/-- Optional object property whose TS type is `T | null` (`key?: T | null`),
    decoding absent -> `none`, `null` -> `none`, and value -> `some v`. -/
def propOptionalNull {α : Type} (key : String) (c : TsJsonCodec α) : TsJPropCodec (Option α) (Option α) where
  prop :=
    { decode := fun j =>
        match j with
        | .obj m =>
          match m.get? key with
          | none => .ok none
          | some .null => .ok none
          | some v => some <$> mapDecodeErr (.atKey key) (c.codec.decode v)
        | _ => .error (.typeMismatch "Object")
      encode := fun
        | none => ([], none)
        | some a => ([(key, Codec.encodeRaw c.codec a)], some a) }
  fields := [{ name := key, type := .nullable c.ts, optional := true }]

/-- Optional object property preserving absent (`none`) vs explicit `null` (`some none`) vs value (`some (some v)`). -/
def propOptionalTri {α : Type} (key : String) (c : TsJsonCodec α) :
    TsJPropCodec (Option (Option α)) (Option (Option α)) where
  prop := JsonCodec.propOptional key (nullable c).codec
  fields := [{ name := key, type := .nullable c.ts, optional := true }]

def propDefault {α : Type} (key : String) (defaultVal : α) (c : TsJsonCodec α) :
    TsJPropCodec α α where
  prop := JsonCodec.propDefault key defaultVal c.codec
  fields := [{ name := key, type := c.ts, optional := true }]

/-- Required in TS (`key: T`), but falls back to `defaultVal` when decoding absent JSON key. -/
def propDefaultReq {α : Type} (key : String) (defaultVal : α) (c : TsJsonCodec α) :
    TsJPropCodec α α where
  prop := JsonCodec.propDefault key defaultVal c.codec
  fields := [{ name := key, type := c.ts, optional := false }]

/-- Helper to combine a constant literal tag field with an object `TsJPropCodec α α`
    without changing the Lean constructor arity. -/
def withTagField {α : Type} (key expected : String) (props : TsJPropCodec α α) :
    TsJPropCodec α α :=
  (fun _ a => a)
    <$> ((fun _ => ()) ~: propTag key expected)
    <*> props

/-- Discriminated union codec over a JSON object's `tagKey` field. -/
def taggedUnion {α : Type} (name tagKey : String)
    (cases : List (String × TsJsonCodec α))
    (tagOf : α → String) : TsJsonCodec α :=
  { codec := Codec.codec'
      (fun j => JsonCodec.mapDecodeErr (.named name) do
        let obj ← JsonCodec.jobject.decode j
        let tag ← (JsonCodec.prop tagKey JsonCodec.string).decode obj
        match cases.find? (fun p => p.1 == tag) with
        | some (_, c) => c.codec.decode j
        | none => .error (.atKey tagKey (.unexpectedValue (.str tag))))
      (fun a =>
        let tag := tagOf a
        match cases.find? (fun p => p.1 == tag) with
        | some (_, c) => Codec.encodeRaw c.codec a
        | none => .null)
    ts := .union (cases.map (fun (_, c) => c.ts)) }

end TsJsonCodecExtra
