import LeanServerParserModel
import Spec

open System IO
open Spec

namespace LeanServerParserModel

private def normalizeOutput (s : String) : String := trimStr s

private def goldenRoot : FilePath := "../server/ai-responses-golden-files"

private def enumerateGoldenDirs : IO (List (String × FilePath)) := do
  let entries ← goldenRoot.readDir
  let mut dirs : Array FilePath := #[]
  for e in entries do
    let p := e.root / e.fileName
    if (← p.isDir) then
      dirs := dirs.push p
  let sorted := dirs.toList.mergeSort (fun a b => a.toString < b.toString)
  pure <| sorted.map fun p => (p.fileName.getD p.toString, p)

private def doRegen : IO Unit := do
  for (name, dir) in (← enumerateGoldenDirs) do
    let inputPath := dir / "input"
    let expectedPath := dir / "expected"
    if !(← inputPath.pathExists) then
      IO.println s!"[SKIP] {name}: no input file"
      continue
    let input ← IO.FS.readFile inputPath
    let actual := normalizeOutput (formatParseResult (parseResponse input))
    IO.FS.writeFile expectedPath (actual ++ "\n")
    IO.println s!"[REGEN] {name}"

private def verifyGolden (name : String) (dir : FilePath) : IO Unit := do
  let inputPath := dir / "input"
  let expectedPath := dir / "expected"
  if !(← inputPath.pathExists) then
    IO.println s!"[SKIP] {name}: no input file"
    return
  let input ← IO.FS.readFile inputPath
  let actual := normalizeOutput (formatParseResult (parseResponse input))
  if !(← expectedPath.pathExists) then
    throw <| IO.userError s!"{name}: no expected file"
  let expected ← IO.FS.readFile expectedPath
  let expectedNorm := normalizeOutput expected
  if actual != expectedNorm then
    let expPrev := (expectedNorm.take 200).toString
    let actPrev := (actual.take 200).toString
    throw <| IO.userError s!"{name}: output mismatch\n  expected: {expPrev}\n  actual:   {actPrev}"

private def buildSpec (dirs : List (String × FilePath)) : Spec := do
  for (name, dir) in dirs do
    it name (verifyGolden name dir)

def runTestMain (args : List String) : IO UInt32 := do
  if args.contains "--regen" then
    doRegen
    pure 0
  else
    let dirs ← enumerateGoldenDirs
    let spec := buildSpec dirs
    Spec.runSpecAndReturnExitCode args Spec.defaultReporterBuilders spec

end LeanServerParserModel

def main (args : List String) : IO UInt32 :=
  LeanServerParserModel.runTestMain args
