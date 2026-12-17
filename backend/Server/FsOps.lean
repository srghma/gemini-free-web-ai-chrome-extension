module

public import Common.Exec
public import LeanTea.Net.SafePath
public import ApiTypes.Frontend.PlanExtract.In
public import ApiTypes.Frontend.PlanExtract.Out
public import ApiTypes.Frontend.ApplyExtract.In
public import ApiTypes.Frontend.ApplyExtract.Out

@[expose] public section

namespace Server

open ApiTypes.Frontend.PlanExtract
open ApiTypes.Frontend.ApplyExtract

private def splitParentAndBase (raw : String) : String × String :=
  let cleaned := if raw.endsWith "/" && raw.length > 1 then (raw.dropEnd 1).toString else raw
  let parts := cleaned.splitOn "/"
  match parts.reverse with
  | [] => (".", "")
  | [single] => (".", single)
  | base :: revParent =>
    let parent := String.intercalate "/" revParent.reverse
    (if parent.isEmpty then "/" else parent, base)

/-- Autocomplete directory names matching `partialPath` relative to `cwd`. -/
def listDirectories (cwd : String) (partialPath : String) : IO (Array String) := do
  let raw := partialPath.trimAscii.copy
  let baseDir : System.FilePath := ⟨cwd⟩
  let (searchDir, prefixStr, displayBase) ← do
    if raw.isEmpty then
      pure (baseDir, "", "")
    else
      let expanded ← Common.expandHome raw
      let expandedFp : System.FilePath := ⟨expanded⟩
      let isExistingDir ←
        if expandedFp.isAbsolute && raw == expanded then
          if ← expandedFp.pathExists then expandedFp.isDir else pure false
        else pure false
      if raw.endsWith "/" || isExistingDir then
        let sd ← Common.resolvePath baseDir raw
        let db := if raw.endsWith "/" then raw else s!"{raw}/"
        pure (sd, "", db)
      else
        let (parentPart, basePart) := splitParentAndBase raw
        if raw.startsWith "~" then
          let pTarget := if parentPart == "." then "~" else parentPart
          let sd ← Common.resolvePath baseDir pTarget
          let db := if parentPart == "." then "~/" else s!"{parentPart}/"
          pure (sd, basePart, db)
        else if expandedFp.isAbsolute then
          let pTarget := if parentPart == "." then "/" else parentPart
          let sd : System.FilePath := ⟨LeanTea.Net.SafePath.normalise pTarget⟩
          let db := if sd.toString == "/" then "/" else s!"{sd}/"
          pure (sd, basePart, db)
        else
          let sd ← Common.resolvePath baseDir parentPart
          let db := if parentPart == "." then "" else s!"{parentPart}/"
          pure (sd, basePart, db)

  if !(← searchDir.pathExists) || !(← searchDir.isDir) then
    return #[]
  try
    let entries ← searchDir.readDir
    let mut dirs : Array String := #[]
    for e in entries do
      let name := e.fileName
      let isDir ← try e.path.isDir catch _ => pure false
      if isDir then
        if (!name.startsWith "." || prefixStr.startsWith ".") &&
           (prefixStr.isEmpty || name.startsWith prefixStr) then
          dirs := dirs.push name
    let sorted := dirs.qsort (· < ·)
    let capped := sorted.extract 0 (min sorted.size 30)
    return capped.map (fun name => s!"{displayBase}{name}/")
  catch _ =>
    return #[]

/-- Preview creating/updating extracted files relative to `cwd`. -/
def planWriteFiles (cwd : String) (items : Array ApplyExtractFileInput) :
    IO (Array PlannedWriteItem) := do
  let baseDir : System.FilePath := ⟨cwd⟩
  let mut out : Array PlannedWriteItem := #[]
  for item in items do
    let relPath := item.relativePath.trimAscii.copy
    if !relPath.isEmpty then
      let resolved ← Common.resolvePath baseDir relPath
      let fullPath := LeanTea.Net.SafePath.normalise resolved.toString
      let normalizedNew := Common.normalizeFileContent item.content.toSlice
      let sizeBytes := normalizedNew.toUTF8.size
      let mut existingContent := ""
      let mut action := ExtractAction.create
      if ← resolved.pathExists then
        if ← resolved.isDir then
          action := .error
        else
          existingContent := (← IO.FS.readFile resolved).replace "\r\n" "\n"
          action := if existingContent == normalizedNew then .unchanged else .update
      out := out.push {
        relativePath := relPath
        fullPath := fullPath
        content := item.content
        normalizedNewContent := normalizedNew
        existingContent := existingContent
        action := action
        sizeBytes := sizeBytes
      }
  return out

/-- Apply selected file writes relative to `cwd`. -/
def applyWriteFiles (cwd : String) (items : Array ApplyExtractFileInput) :
    IO (Array ExtractApplyResultItem) := do
  let baseDir : System.FilePath := ⟨cwd⟩
  let mut out : Array ExtractApplyResultItem := #[]
  for item in items do
    let relPath := item.relativePath.trimAscii.copy
    if !relPath.isEmpty then
      let res ← Common.execWriteFile baseDir relPath item.content
      let msg := if res.exitCode == 0 then res.stdout else res.stderr
      out := out.push {
        relativePath := relPath
        ok := res.exitCode == 0
        output := msg
      }
  return out

end Server
