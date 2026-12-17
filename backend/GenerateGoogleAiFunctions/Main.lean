module

public import Lean.Data.Json
public import GenerateGoogleAiFunctions.ToJson

@[expose] public section

def main (args : List String) : IO UInt32 := do
  if args.length > 1 then
    IO.eprintln "Usage: generate-google-ai-functions [output.json]"
    return 2

  let outPath : System.FilePath := match args with
    | [path] => path
    | _ => "google-ai-functions.json"

  match GenerateGoogleAiFunctions.buildDeclarations with
  | .error err =>
    IO.eprintln s!"Error: {err}"
    return 1
  | .ok declarations =>
    let jsonStr := (Lean.Json.arr declarations).compress ++ "\n"
    IO.FS.writeFile outPath jsonStr
    IO.println s!"Wrote {declarations.size} declarations to {outPath}"
    return 0
