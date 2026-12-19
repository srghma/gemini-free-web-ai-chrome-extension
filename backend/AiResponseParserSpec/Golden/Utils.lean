module

public import AiResponseParser

@[expose] public section

open System IO
open AiResponseParser

namespace AiResponseParserSpec.Golden

def normalizeOutput (s : String) : String := (String.trimAscii s).copy

def goldenRoot : FilePath := "AiResponseParserSpec/Golden/golden"

def enumerateGoldenDirs : IO (List (String × FilePath)) := do
  let entries ← goldenRoot.readDir
  let mut dirs : Array FilePath := #[]
  for e in entries do
    let p := e.root / e.fileName
    if (← p.isDir) then
      dirs := dirs.push p
  let sorted := dirs.toList.mergeSort (fun a b => a.toString < b.toString)
  pure <| sorted.map fun p => (p.fileName.getD p.toString, p)

def doRegen : IO Unit := do
  for (name, dir) in (← enumerateGoldenDirs) do
    let inputPath := dir / "input"
    let expectedPath := dir / "expected"
    if !(← inputPath.pathExists) then
      IO.println s!"[SKIP] {name}: no input file"
      continue
    let input ← IO.FS.readFile inputPath
    let timeout := ValidMinutesDuration.ofHours 1
    let actual := normalizeOutput (formatParseResult timeout (parseResponseWithDefault timeout input))
    IO.FS.writeFile expectedPath (actual ++ "\n")
    IO.println s!"[REGEN] {name}"

def verifyGolden (name : String) (dir : FilePath) : IO Unit := do
  let inputPath := dir / "input"
  let expectedPath := dir / "expected"
  if !(← inputPath.pathExists) then
    IO.println s!"[SKIP] {name}: no input file"
    return
  let input ← IO.FS.readFile inputPath
  let timeout := ValidMinutesDuration.ofHours 1
  let actual := normalizeOutput (formatParseResult timeout (parseResponseWithDefault timeout input))
  if !(← expectedPath.pathExists) then
    throw <| IO.userError s!"{name}: no expected file"
  let expected ← IO.FS.readFile expectedPath
  let expectedNorm := normalizeOutput expected
  if actual != expectedNorm then
    let expPrev := (expectedNorm.take 200).toString
    let actPrev := (actual.take 200).toString
    throw <| IO.userError s!"{name}: output mismatch\n  expected: {expPrev}\n  actual:   {actPrev}"

end AiResponseParserSpec.Golden
