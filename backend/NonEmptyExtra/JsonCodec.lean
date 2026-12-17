module

-- ==== FILE: backend/NonEmptyExtra/JsonCodec.lean ====
public import NonEmpty.String.Basic
public import NonEmpty.StringSlice.Basic
public import NonEmpty.ListCorrectByConstruction.Basic
public import Codec
public import JsonCodec

@[expose] public section

namespace NonEmptyExtra

open NonEmpty.String
open NonEmpty.StringSlice
open NonEmpty.ListCorrectByConstruction

def stringSliceCodec : JsonCodec.JsonCodec String.Slice :=
  Codec.codec'
    (fun j => String.toSlice <$> JsonCodec.string.decode j)
    (fun s => JsonCodec.string.encodeRaw s.copy)

def nonEmptyStrSliceCodec : JsonCodec.JsonCodec String.Slice :=
  JsonCodec.prismaticCodec "NonEmptyStringSlice"
    (fun s => if s.isEmpty then none else some s.toSlice)
    (·.copy)
    JsonCodec.string

def nonEmptyStringCodec : JsonCodec.JsonCodec NonEmptyString :=
  JsonCodec.prismaticCodec "NonEmptyString"
    NonEmptyString.fromString?
    NonEmptyString.toString
    JsonCodec.string

def nonEmptyStringSliceCodec : JsonCodec.JsonCodec NonEmptyStringSlice :=
  JsonCodec.prismaticCodec "NonEmptyStringSlice"
    (fun s => NonEmptyStringSlice.fromSlice? s.toSlice)
    NonEmptyStringSlice.toString
    JsonCodec.string

def nonEmptyListCodec {α : Type} (c : JsonCodec.JsonCodec α) :
    JsonCodec.JsonCodec (NonEmptyList α) :=
  JsonCodec.prismaticCodec "NonEmptyList"
    (fun | [] => none | x :: xs => some ⟨x, xs⟩)
    (fun nel => nel.head :: nel.tail)
    (JsonCodec.list c)

end NonEmptyExtra
