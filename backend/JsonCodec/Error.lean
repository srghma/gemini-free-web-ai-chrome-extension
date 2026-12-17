module

-- ==== FILE: backend/JsonCodec/Error.lean ====
public import Lean.Data.Json

@[expose] public section

namespace JsonCodec

inductive JsonDecodeError where
  | typeMismatch (expected : String)
  | unexpectedValue (json : Lean.Json)
  | atIndex (idx : Nat) (err : JsonDecodeError)
  | atKey (key : String) (err : JsonDecodeError)
  | named (name : String) (err : JsonDecodeError)
  | missingValue
  deriving BEq, Inhabited

@[inline] partial def JsonDecodeError.pretty : JsonDecodeError → String
  | .typeMismatch ty => s!"  Expected value of type '{ty}'."
  | .unexpectedValue val => s!"  Unexpected value {val.compress}."
  | .atIndex ix inner => s!"  At array index {ix}:\n{inner.pretty}"
  | .atKey key inner => s!"  At object key {key}:\n{inner.pretty}"
  | .named name inner => s!"  Under '{name}':\n{inner.pretty}"
  | .missingValue => "  No value was found."

@[inline] def printJsonDecodeError (err : JsonDecodeError) : String :=
  "An error occurred while decoding a JSON value:\n" ++ err.pretty

@[inline] instance : ToString JsonDecodeError where
  toString := printJsonDecodeError

end JsonCodec
