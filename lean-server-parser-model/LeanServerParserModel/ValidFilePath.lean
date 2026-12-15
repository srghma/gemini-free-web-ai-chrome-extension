namespace LeanServerParserModel

/-- Validated non-empty file path without NUL or newline control characters. -/
structure ValidFilePath where
  path : System.FilePath
  nonEmpty : !path.toString.isEmpty
  noControl : !(path.toString.any (fun c => c == '\x00' || c == '\n' || c == '\r'))
  deriving BEq, Repr

instance : ToString ValidFilePath where
  toString p := p.path.toString

def ValidFilePath.fromString? (s : String) : Option ValidFilePath :=
  let fp : System.FilePath := ⟨s⟩
  if h1 : !fp.toString.isEmpty then
    if h2 : !(fp.toString.any (fun c => c == '\x00' || c == '\n' || c == '\r')) then
      some ⟨fp, h1, h2⟩
    else none
  else none

end LeanServerParserModel
