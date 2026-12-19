module

@[expose] public section

namespace AiResponseParser

/-- Validated non-empty file path without NUL or newline control characters. -/
structure ValidFilePath where
  path : System.FilePath
  nonEmpty : !path.toString.isEmpty
  noControl : !(path.toString.any (fun c => c == '\x00' || c == '\n' || c == '\r'))
  deriving BEq, Repr

instance : Hashable ValidFilePath where
  hash p := hash p.path.toString

@[inline] def ValidFilePath.toString (p : ValidFilePath) := p.path.toString

@[inline] instance : ToString ValidFilePath where
  toString := ValidFilePath.toString

-- TODO: no need for Slice, waiting for Path
@[inline] def ValidFilePath.fromString? (s : String) : Option ValidFilePath :=
  let fp : System.FilePath := ⟨s⟩ -- TODO: can exec later thus accept Slice?
  if h1 : !fp.toString.isEmpty then
    if h2 : !(fp.toString.any (fun c => c == '\x00' || c == '\n' || c == '\r')) then
      some ⟨fp, h1, h2⟩
    else none
  else none

end AiResponseParser
