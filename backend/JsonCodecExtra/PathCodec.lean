module

public import Lean.Data.Json
public import Codec
public import JsonCodec.Basic

@[expose] public section


/-
used in JsonToolProviders.lean

generic, but downside is that needs to know which json path it is currently parsing

alternative is to make several parsers per supported ai

```lean
def extractOpenAI : Json → Option (List ExtractedToolCall)
def extractGemini : Json → Option (List ExtractedToolCall)
def extractAnthropic : Json → Option (List ExtractedToolCall)
def extractGeneric : Json → Option (List ExtractedToolCall)
```
-/

namespace JsonCodec

open Lean

inductive PathSeg where
  | key (name : String)
  | index (idx : Nat)
  deriving BEq, DecidableEq, Repr

abbrev Path := List PathSeg
abbrev PathM := ReaderT Path (Except JsonDecodeError)
abbrev PathJsonCodec (valIn : Type) (valOut : Type := valIn) := Codec PathM Json Json valIn valOut

namespace PathJsonCodec

@[inline] def lift {α : Type} (c : JsonCodec α) : PathJsonCodec α :=
  Codec.hoist (fun m _ => m) c

@[inline] def run {α : Type} (c : PathJsonCodec α) (j : Json) (initPath : Path := []) :
    Except JsonDecodeError α :=
  (c.decode j).run initPath

@[inline] def currentPath : PathJsonCodec Path :=
  { decode := fun _ => read
    encode := fun p => (.null, p) }

@[inline] def withSeg {α : Type} (seg : PathSeg) (c : PathJsonCodec α) : PathJsonCodec α where
  decode j := fun path => c.decode j (path ++ [seg])
  encode a := c.encode a

@[inline] def orElseLazy {α : Type} (c1 : PathJsonCodec α) (c2 : Unit → PathJsonCodec α) :
    PathJsonCodec α where
  decode j := fun path =>
    match (c1.decode j).run path with
    | .ok v => .ok v
    | .error _ => ((c2 ()).decode j).run path
  encode := c1.encode

def firstOf {α : Type} (fst : PathJsonCodec α) :
    List (Unit → PathJsonCodec α) → PathJsonCodec α
  | [] => fst
  | c :: cs => orElseLazy fst (fun _ => firstOf (c ()) cs)

@[inline] def guardNonEmpty {α : Type} (name : String) (c : PathJsonCodec (List α)) :
    PathJsonCodec (List α) where
  decode j := fun path => do
    let xs ← (c.decode j).run path
    if xs.isEmpty then .error (.named name .missingValue)
    else .ok xs
  encode := c.encode

def atKey {α : Type} (k : String) (c : PathJsonCodec α) : PathJsonCodec α where
  decode j := fun path =>
    match j with
    | .obj m =>
      match m.get? k with
      | some v => mapDecodeErr (.atKey k) ((c.decode v).run (path ++ [.key k]))
      | none => .error (.atKey k .missingValue)
    | _ => .error (.typeMismatch "Object")
  encode a :=
    let (v, out) := c.encode a
    (Json.mkObj [(k, v)], out)

def atFirstKeyTagged {α : Type} (keys : List String) (c : String → PathJsonCodec α) :
    PathJsonCodec α where
  decode j := fun path =>
    match j with
    | .obj m =>
      let rec tryKeys : List String → Except JsonDecodeError α
        | [] => .error (.named "FirstKey" .missingValue)
        | k :: ks =>
          match m.get? k with
          | some v =>
            match mapDecodeErr (.atKey k) (((c k).decode v).run (path ++ [.key k])) with
            | .ok res => .ok res
            | .error _ => tryKeys ks
          | none => tryKeys ks
      tryKeys keys
    | _ => .error (.typeMismatch "Object")
  encode a :=
    match keys with
    | [] => (.null, a)
    | k :: _ =>
      let (v, out) := (c k).encode a
      (Json.mkObj [(k, v)], out)

@[inline] def atFirstKey {α : Type} (keys : List String) (c : PathJsonCodec α) :
    PathJsonCodec α :=
  atFirstKeyTagged keys (fun _ => c)

def collectArray {α : Type} (itemCodec : PathJsonCodec (List α)) : PathJsonCodec (List α) where
  decode j := fun path =>
    match j with
    | .arr arr => do
      let (_, acc) := arr.foldl (fun (st : Nat × Array α) item =>
        let (idx, out) := st
        let itemPath := path ++ [.index idx]
        let out' := match (itemCodec.decode item).run itemPath with
          | .ok xs => xs.foldl Array.push out
          | .error _ => out
        (idx + 1, out')) (0, (#[]).markLinear)
      if acc.isEmpty then .error (.named "EmptyCollectedArray" .missingValue)
      else .ok acc.toList
    | _ => .error (.typeMismatch "Array")
  encode xs := (.arr #[], xs)

end PathJsonCodec

end JsonCodec
