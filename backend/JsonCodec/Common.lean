module

public import Std.Data.HashMap
public import Std.Data.HashSet
public import JsonCodec.Basic
public import JsonCodec.Sum

@[expose] public section

namespace JsonCodec

open Lean

def nullable {α : Type} (c : JsonCodec α) : JsonCodec (Option α) :=
  Codec.codec'
    (fun j => match j with | .null => .ok none | _ => some <$> c.decode j)
    (fun | none => .null | some a => Codec.encodeRaw c a)

def taggedOption {α : Type} (c : JsonCodec α) : JsonCodec (Option α) :=
  taggedSum "Maybe"
    (fun b => if b then "Just" else "Nothing")
    (fun | "Nothing" => some false | "Just" => some true | _ => none)
    (fun | false => .inl none | true => .inr (fun j => some <$> c.decode j))
    (fun | none => (false, none) | some a => (true, some (Codec.encodeRaw c a)))

def tuple {α β : Type} (ca : JsonCodec α) (cb : JsonCodec β) : JsonCodec (α × β) :=
  indexedArray "Tuple" <|
    Prod.mk
      <$> Prod.fst ~ index 0 ca
      <*> Prod.snd ~ index 1 cb

def taggedEither {α β : Type} (ca : JsonCodec α) (cb : JsonCodec β) : JsonCodec (Sum α β) :=
  taggedSum "Either"
    (fun b => if b then "Left" else "Right")
    (fun | "Left" => some true | "Right" => some false | _ => none)
    (fun
      | true => .inr (fun j => Sum.inl <$> ca.decode j)
      | false => .inr (fun j => Sum.inr <$> cb.decode j))
    (fun
      | .inl a => (true, some (Codec.encodeRaw ca a))
      | .inr b => (false, some (Codec.encodeRaw cb b)))

def assocList {α β : Type} (ca : JsonCodec α) (cb : JsonCodec β) : JsonCodec (List (α × β)) :=
  named "Map" (list (tuple ca cb))

def strMap {α : Type} (c : JsonCodec α) : JsonCodec (Std.HashMap String α) :=
  Codec.codec'
    (fun j => do
      let obj ← jobject.decode j
      match obj with
      | .obj m =>
        m.foldlM (fun acc k v => do
          let decoded ← mapDecodeErr (.atKey k) (c.decode v)
          return acc.insert k decoded) {}
      | _ => .error (.typeMismatch "Object"))
    (fun hm =>
      let pairs := hm.fold (fun acc k v => (k, Codec.encodeRaw c v) :: acc) []
      Json.mkObj pairs)

def hashSet {α : Type} [BEq α] [Hashable α] (c : JsonCodec α) : JsonCodec (Std.HashSet α) :=
  Codec.codec'
    (fun j => do
      let arr ← mapDecodeErr (.named "Set") ((array c).decode j)
      return Std.HashSet.ofArray arr)
    (fun hs => (array c).encodeRaw hs.toArray)

end JsonCodec
