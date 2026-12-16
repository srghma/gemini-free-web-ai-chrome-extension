-- ==== FILE: backend/JsonCodec/Basic.lean ====
import Lean.Data.Json
import Codec
import JsonCodec.Error

namespace JsonCodec

open Lean

abbrev JsonCodec (α : Type) :=
  Codec' (Except JsonDecodeError) Json α

-- NOTE:
-- I could leave
-- ```lean
-- abbrev JIndexedCodec (α : Type) :=
--   Codec (Except JsonDecodeError) (Array Json) (List Json) α α
--
-- abbrev JPropCodec (α : Type) :=
--   Codec (Except JsonDecodeError) Json (List (String × Json)) α α
-- ```
--
-- but it would require to write
--
-- ```lean
-- def tuple {α β : Type} (ca : JsonCodec α) (cb : JsonCodec β) : JsonCodec (α × β) :=
--   indexedArray "Tuple" <|
--     Prod.mk
--       <$> Prod.fst ~ index 0 ca
--       <*> Prod.snd ~ index 1 cb
-- ```
--
-- as
--
-- ```lean
-- def tuple {α β : Type}
--     (ca : JsonCodec α) (cb : JsonCodec β) : JsonCodec (α × β) :=
--   indexedArray "Tuple" <|
--     Seq.seq
--       (f := Codec (Except JsonDecodeError) (Array Json) (List Json) (α × β))
--       (Functor.map
--         (f := Codec (Except JsonDecodeError) (Array Json) (List Json) (α × β))
--         Prod.mk
--         (Prod.fst ~ index 0 ca))
--       (fun _ => Prod.snd ~ index 1 cb)
-- ```

abbrev JIndexedCodec (valIn : Type) (valOut : Type := valIn) :=
  Codec (Except JsonDecodeError) (Array Json) (List Json) valIn valOut

abbrev JPropCodec (valIn : Type) (valOut : Type := valIn) :=
  Codec (Except JsonDecodeError) Json (List (String × Json)) valIn valOut

@[inline] def mapDecodeErr {α : Type} (f : JsonDecodeError → JsonDecodeError) :
    Except JsonDecodeError α → Except JsonDecodeError α
  | .ok a => .ok a
  | .error e => .error (f e)

@[inline] def jsonPrimCodec {α : Type} (ty : String)
    (dec : Json → Option α) (enc : α → Json) : JsonCodec α :=
  Codec.codec'
    (fun j => match dec j with | some v => .ok v | none => .error (.typeMismatch ty))
    enc

@[inline] def json : JsonCodec Json :=
  Codec.identity

@[inline] def null : JsonCodec Unit :=
  jsonPrimCodec "Null"
    (fun | .null => some () | _ => none)
    (fun _ => .null)

@[inline] def boolean : JsonCodec Bool :=
  jsonPrimCodec "Boolean"
    (fun | .bool b => some b | _ => none)
    Json.bool

@[inline] def number : JsonCodec JsonNumber :=
  jsonPrimCodec "Number"
    (fun | .num n => some n | _ => none)
    Json.num

@[inline] def int : JsonCodec Int :=
  jsonPrimCodec "Int"
    (fun | .num n => if n.exponent == 0 then some n.mantissa else none | _ => none)
    (fun i => .num ⟨i, 0⟩)

@[inline] def nat : JsonCodec Nat :=
  jsonPrimCodec "Nat"
    (fun | .num n => if n.exponent == 0 && n.mantissa >= 0 then some n.mantissa.toNat else none | _ => none)
    (fun n => .num ⟨n, 0⟩)

@[inline] def string : JsonCodec String :=
  jsonPrimCodec "String"
    (fun | .str s => some s | _ => none)
    Json.str

@[inline] def char : JsonCodec Char :=
  jsonPrimCodec "Char"
    (fun | .str s => if s.length == 1 then s.toSlice.front? else none | _ => none)
    (fun c => .str (String.singleton c))

@[inline] def jarray : JsonCodec (Array Json) :=
  jsonPrimCodec "Array"
    (fun | .arr a => some a | _ => none)
    Json.arr

@[inline] def jobject : JsonCodec Json :=
  jsonPrimCodec "Object"
    (fun | j@(.obj _) => some j | _ => none)
    id

@[inline] def array {α : Type} (c : JsonCodec α) : JsonCodec (Array α) :=
  Codec.codec'
    (fun j => do
      let arr ← jarray.decode j
      let (_, out) ← arr.foldlM (fun (idx, acc) item => do
        match c.decode item with
        | .ok v => return (idx + 1, acc.push v)
        | .error e => throw (.atIndex idx e)) (0, Array.mkEmpty arr.size)
      return out)
    (fun a => .arr (a.map (Codec.encodeRaw c)))

def list {α : Type} (c : JsonCodec α) : JsonCodec (List α) :=
  Codec.codec'
    (fun j => Array.toList <$> (array c).decode j)
    (fun xs => (array c).encodeRaw xs.toArray)

def indexedArray {α : Type} (name : String) (c : JIndexedCodec α) : JsonCodec α :=
  Codec.codec'
    (fun j => do
      let arr ← mapDecodeErr (.named name) (jarray.decode j)
      mapDecodeErr (.named name) (c.decode arr))
    (fun a => .arr (c.encode a).1.toArray)

def index {α : Type} (ix : Nat) (c : JsonCodec α) : JIndexedCodec α where
  decode xs :=
    match xs[ix]? with
    | some j => mapDecodeErr (.atIndex ix) (c.decode j)
    | none => .error (.atIndex ix .missingValue)
  encode a := ([Codec.encodeRaw c a], a)

def object {α : Type} (name : String) (c : JPropCodec α) : JsonCodec α :=
  Codec.codec'
    (fun j => do
      let obj ← mapDecodeErr (.named name) (jobject.decode j)
      mapDecodeErr (.named name) (c.decode obj))
    (fun a => Json.mkObj (c.encode a).1)

@[inline] private def lookupObjField? (j : Json) (key : String) : Option Json :=
  match j with
  | .obj m => m.get? key
  | _ => none

def prop {α : Type} (key : String) (c : JsonCodec α) : JPropCodec α where
  decode j :=
    match j with
    | .obj m =>
      match m.get? key with
      | some v => mapDecodeErr (.atKey key) (c.decode v)
      | none => .error (.atKey key .missingValue)
    | _ => .error (.typeMismatch "Object")
  encode a := ([(key, Codec.encodeRaw c a)], a)

def propOptional {α : Type} (key : String) (c : JsonCodec α) : JPropCodec (Option α) where
  decode j :=
    match j with
    | .obj m =>
      match m.get? key with
      | some v => some <$> mapDecodeErr (.atKey key) (c.decode v)
      | none => .ok none
    | _ => .error (.typeMismatch "Object")
  encode
    | none => ([], none)
    | some a => ([(key, Codec.encodeRaw c a)], some a)

/-- Lenient optional field: returns `none` if the key is missing or fails to decode. -/
def propOptionalTry {α : Type} (key : String) (c : JsonCodec α) : JPropCodec (Option α) where
  decode j :=
    match j with
    | .obj _ =>
      match lookupObjField? j key with
      | some v => match c.decode v with | .ok a => .ok (some a) | .error _ => .ok none
      | none => .ok none
    | _ => .error (.typeMismatch "Object")
  encode
    | none => ([], none)
    | some a => ([(key, Codec.encodeRaw c a)], some a)

/-- Lenient first-match optional field across alias keys; encodes using `keys.head?`. -/
def propOptionalFirst {α : Type} (keys : List String) (c : JsonCodec α) : JPropCodec (Option α) where
  decode j :=
    match j with
    | .obj m =>
      let hit := keys.findSome? fun k =>
        match m.get? k with
        | some v => match c.decode v with | .ok a => some a | .error _ => none
        | none => none
      .ok hit
    | _ => .error (.typeMismatch "Object")
  encode opt :=
    match opt, keys with
    | some a, k :: _ => ([(k, Codec.encodeRaw c a)], some a)
    | _, _ => ([], opt)

def propDefault {α : Type} (key : String) (defaultVal : α) (c : JsonCodec α) : JPropCodec α where
  decode j :=
    match j with
    | .obj m =>
      match m.get? key with
      | some v => mapDecodeErr (.atKey key) (c.decode v)
      | none => .ok defaultVal
    | _ => .error (.typeMismatch "Object")
  encode a := ([(key, Codec.encodeRaw c a)], a)

-- Non provided. Discouraged.
-- partial def fix {α : Type} [Inhabited α] (f : JsonCodec α → JsonCodec α) : JsonCodec α :=
--   Codec.fix f

def named {α : Type} (name : String) (c : JsonCodec α) : JsonCodec α :=
  Codec.codec'
    (fun j => mapDecodeErr (.named name) (c.decode j))
    (Codec.encodeRaw c)

def prismaticCodec {α β : Type} (name : String)
    (preview : α → Option β) (review : β → α) (c : JsonCodec α) : JsonCodec β :=
  Codec.codec'
    (fun j => do
      let a ← c.decode j
      match preview a with
      | some b => .ok b
      | none => .error (.named name (.unexpectedValue j)))
    (fun b => Codec.encodeRaw c (review b))

end JsonCodec
