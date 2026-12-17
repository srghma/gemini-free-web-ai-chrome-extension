module

public import Std.Data.HashMap
public import JsonCodec.Basic
public import JsonCodec.Common

@[expose] public section

namespace JsonCodec.Compat

open Lean

def maybe {α : Type} (c : JsonCodec α) : JsonCodec (Option α) :=
  Codec.codec'
    (fun j => match j with
      | .null => .ok none
      | _ => mapDecodeErr (.named "Maybe") (some <$> c.decode j))
    (fun
      | none => .null
      | some a => Codec.encodeRaw c a)

def strMap {α : Type} (c : JsonCodec α) : JsonCodec (Std.HashMap String α) :=
  named "StrMap" (JsonCodec.strMap c)

def exceptCodec {ε α : Type} (ce : JsonCodec.JsonCodec ε) (ca : JsonCodec.JsonCodec α) :
  JsonCodec.JsonCodec (Except ε α) :=
JsonCodec.taggedSum "Except"
  (fun b => if b then "ok" else "error")
  (fun | "ok" => some true | "error" => some false | _ => none)
  (fun
    | true => .inr (fun j => .ok <$> ca.decode j)
    | false => .inr (fun j => .error <$> ce.decode j))
  (fun
    | .ok a => (true, some (Codec.encodeRaw ca a))
    | .error e => (false, some (Codec.encodeRaw ce e)))

end JsonCodec.Compat
