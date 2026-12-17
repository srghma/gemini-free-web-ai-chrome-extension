module

public import ApiTypes
public import TsJsonCodecExtra

@[expose] public section

open TsJsonCodecExtra

private partial def cleanTsDir (dir : System.FilePath) : IO Unit := do
  if ← dir.pathExists then
    for entry in ← dir.readDir do
      let p := entry.path
      if ← p.isDir then
        cleanTsDir p
      else if p.toString.endsWith ".ts" then
        IO.FS.removeFile p

private def groupByRelFile (decls : List TsDecl) : List (String × List TsDecl) := Id.run do
  let mut acc : List (String × List TsDecl) := []
  for d in decls do
    match acc.find? (fun p => p.1 == d.relFile) with
    | some _ =>
      acc := acc.map (fun (k, v) => if k == d.relFile then (k, v ++ [d]) else (k, v))
    | none =>
      acc := acc ++ [(d.relFile, [d])]
  return acc

def main (args : List String) : IO UInt32 := do
  let outRoot : System.FilePath := match args with
    | [dir] => dir
    | _ => "../shared"
  for sub in ["common", "extension", "frontend"] do
    cleanTsDir (outRoot / sub)
  let groups := groupByRelFile ApiTypes.allTsDecls
  for (relFile, decls) in groups do
    let outPath := outRoot / relFile
    if let some parent := outPath.parent then
      IO.FS.createDirAll parent
    let content := renderTsFile relFile decls
    IO.FS.writeFile outPath content
    IO.println s!"[generate-ts] wrote {outPath}"
  IO.println s!"[generate-ts] generated {groups.length} file(s) under {outRoot}"
  return 0
