module

public import Lean.Data.Json
public import AiResponseParser.ToolsCodec

@[expose] public section

namespace GenerateGoogleAiFunctions

open Lean

def buildDeclarations : Except String (Array Json) := do
  let declarations := AiResponseParser.ToolsCodec.googleAiFunctionDeclarations
  let mut seen : List String := []
  for declaration in declarations do
    match declaration.getObjVal? "name" with
    | .ok (.str name) =>
      if seen.contains name then
        throw s!"Duplicate generated Google function name: {name}"
      seen := name :: seen
    | .ok _ =>
      throw "Generated declaration has a missing or non-string name"
    | .error err =>
      throw s!"Generated declaration has no valid name: {err}"
  return declarations

end GenerateGoogleAiFunctions
