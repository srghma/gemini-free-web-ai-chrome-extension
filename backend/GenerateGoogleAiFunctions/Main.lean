import Lean
import GenerateGoogleAiFunctions.ToJson

def main (args : List String) : IO UInt32 := do
  if args.length > 1 then
    IO.eprintln "Usage: generate-google-ai-functions [output.json]"
    return 2

  let outPath : System.FilePath := match args with
    | [path] => path
    | _ => "google-ai-functions.json"

  let sysroot ← Lean.findSysroot
  Lean.initSearchPath sysroot

  let env ← Lean.importModules
    #[{ module := `AiResponseParser.Types }] {}

  let ctx : Lean.Core.Context := {
    toCold := {
      fileName := "<generate-google-ai-functions>"
      fileMap := Lean.FileMap.ofString ""
    }
  }
  let state : Lean.Core.State := { env := env }

  let (declarations, _) ←
    GenerateGoogleAiFunctions.buildDeclarations.toIO ctx state

  let jsonStr := (Lean.Json.arr declarations).pretty ++ "\n"
  IO.FS.writeFile outPath jsonStr

  IO.println s!"Wrote {declarations.size} declarations to {outPath}"
  return 0
