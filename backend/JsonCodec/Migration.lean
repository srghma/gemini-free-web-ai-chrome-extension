module

public import JsonCodec.Basic

@[expose] public section

namespace JsonCodec.Migration

open Lean

def alterField (field : String) (f : Option Json → Option Json) : JsonCodec Json :=
  Codec.codec'
    (fun j => .ok <| match j with
      | .obj m =>
        let m' := match f (m.get? field) with
          | some v => m.insert field v
          | none => m.erase field
        .obj m'
      | other => other)
    id

def addDefaultField (field : String) (defaultVal : Json) : JsonCodec Json :=
  alterField field (fun cur => some (cur.getD defaultVal))

def updateField (field : String) (f : Json → Json) : JsonCodec Json :=
  alterField field (Option.map f)

def addDefaultOrUpdateField (field : String) (f : Option Json → Json) : JsonCodec Json :=
  alterField field (fun cur => some (f cur))

def renameField (oldName newName : String) : JsonCodec Json :=
  Codec.codec'
    (fun j => .ok <| match j with
      | .obj m =>
        match m.get? oldName with
        | some v => .obj ((m.erase oldName).insert newName v)
        | none => j
      | other => other)
    id

def nestForTagged : JsonCodec Json :=
  Codec.codec'
    (fun j => .ok <| match j with
      | .obj m =>
        let mkValue obj :=
          match obj.get? "value" with
          | some val =>
            let obj' := obj.erase "value"
            if obj'.isEmpty then val else .obj obj
          | none => .obj obj
        match m.get? "tag" with
        | none => Json.mkObj [("value", mkValue m)]
        | some tagVal =>
          let m' := m.erase "tag"
          Json.mkObj [("tag", tagVal), ("value", mkValue m')]
      | other => other)
    id

end JsonCodec.Migration
