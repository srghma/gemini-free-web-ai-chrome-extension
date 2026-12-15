import Lean.Data.Json
import LeanServerParserModel

open Lean
open LeanServerParserModel

partial def diffJson (path : String) (actual expected : Json) : Option String :=
  match actual, expected with
  | .null, .null => none
  | .bool a, .bool b =>
    if a == b then none else some s!"{path}: expected {b}, got {a}"
  | .num a, .num b =>
    if a == b then none else some s!"{path}: expected {b}, got {a}"
  | .str a, .str b =>
    if a == b then none else some s!"{path}: expected {repr b}, got {repr a}"
  | .arr a, .arr b =>
    if a.size != b.size then
      some s!"{path}: expected array length {b.size}, got {a.size}"
    else
      (List.range a.size).findSome? fun i =>
        diffJson s!"{path}[{i}]" a[i]! b[i]!
  | .obj a, .obj b =>
    let keysA := a.toList.map (·.1)
    let keysB := b.toList.map (·.1)
    let missing := keysB.filter (fun k => (a.get? k).isNone)
    let extra := keysA.filter (fun k => (b.get? k).isNone)
    if !missing.isEmpty then
      some s!"{path}: missing keys {missing}"
    else if !extra.isEmpty then
      some s!"{path}: unexpected keys {extra}"
    else
      b.toList.findSome? fun (k, expVal) =>
        match a.get? k with
        | some actVal => diffJson s!"{path}.{k}" actVal expVal
        | none => some s!"{path}: missing key {k}"
  | _, _ =>
    some s!"{path}: type mismatch: expected {expected.compress}, got {actual.compress}"

def runGoldenCase (dir : System.FilePath) : IO (Bool × String) := do
  let name := dir.fileName.getD dir.toString
  let inputPath := dir / "input"
  let expectedPath := dir / "expected"
  let input ← IO.FS.readFile inputPath
  let expectedRaw ← IO.FS.readFile expectedPath
  match Json.parse expectedRaw with
  | .error err =>
    return (false, s!"[FAIL] {name}: invalid expected JSON: {err}")
  | .ok expectedJson =>
    let actual := parseResponseToGolden input
    let actualJson := toJson actual
    match diffJson "$" actualJson expectedJson with
    | none => return (true, s!"[PASS] {name}")
    | some diff =>
      return (false, s!"[FAIL] {name}: {diff}")


def checkBool (name : String) (cond : Bool) : IO (Bool × String) :=
  if cond then return (true, s!"[PASS] unit/{name}")
  else return (false, s!"[FAIL] unit/{name}")

def runUnitTests : IO (Nat × Nat) := do
  let checks : List (String × Bool) := [
    ("mdExtractor/banners-directives",
      matchFileBanner "==== FILE: src/server.py ====" == some "src/server.py" &&
      matchWriteDirective "WRITE ./src/foo.ts" == some "./src/foo.ts" &&
      matchWriteDirective "WRITE TO src/bar.py" == some "src/bar.py"),
    ("mdExtractor/headings-labels",
      matchHeadingPath "### `extension/src/content.ts`" == some "extension/src/content.ts" &&
      matchHeadingPath "### 1. src/app.py" == some "src/app.py" &&
      matchListOrLabelPath "1. **`src/index.ts`**:" == some "src/index.ts" &&
      matchListOrLabelPath "File: ./config.json" == some "./config.json" &&
      matchListOrLabelPath "- `tests/test_exec.py`" == some "tests/test_exec.py"),
    ("mdExtractor/extractPathFromLines",
      extractPathFromLines ["First update this file:", "### `src/old.py`", "Actually write to:", "File: server/src/cli.ts:"] == some "server/src/cli.ts" &&
      !isLooksLikePath "https://example.com/a.js" &&
      !isLooksLikePath "justwords"),
    ("commandParser/turn-codeBlocks-zip-pair",
      match parseCommandsFromTurn {
        chatContent := "EXECUTE\nEXECUTE(timeout=5m)"
        codeBlocks := [{ language := "bash", code := "echo hi" }, { language := "py", code := "print(2)" }]
      } with
      | .ok [c1, c2] => c1.lang == .bash && c2.lang == .python && c2.timeout == "5m"
      | _ => false),
    ("commandParser/prose-mention-not-paired",
      match parseCommandsFromTurn {
        chatContent := "I will EXECUTE that for you when ready."
        codeBlocks := [{ language := "python", code := "danger()" }]
      } with
      | .ok [] => true
      | _ => false),
    ("commandParser/count-mismatch-no-double-exec",
      match parseCommandsFromTurn {
        chatContent := "EXECUTE\nEXECUTE"
        codeBlocks := [{ language := "python", code := "danger()" }]
      } with
      | .ok [c] => c.lang == .python && c.code == "danger()"
      | _ => false),
    ("commandParser/allowEmptyLangExecute-false",
      match parseCommands "EXECUTE\n\n```\nprint(\"hi\")\n```" { allowEmptyLangExecute := false } with
      | .ok [] => true
      | _ => false),
    ("toolCalls/content-stripping-xml-and-fenceless",
      let xml := "Let me check:\n<function_calls>\n  <invoke name=\"bash\">\n    <parameter name=\"command\">ls -la</parameter>\n  </invoke>\n</function_calls>"
      let p1 := parseToolCallsFromTokens xml (scanResponseTokens xml)
      let fenceless := "Let me inspect those files.\n\ntool_calls\n[\n  {\"name\": \"bash\", \"arguments\": {\"command\": \"head -200 lib/core/term.ml\"}}\n]"
      let p2 := parseToolCallsFromTokens fenceless (scanResponseTokens fenceless)
      p1.content == "Let me check:" && p1.toolCalls.isSome &&
      p2.content == "Let me inspect those files." && p2.toolCalls.isSome)
  ]
  let mut passed := 0
  let mut failed := 0
  for (name, ok) in checks do
    let (_, msg) ← checkBool name ok
    if ok then
      passed := passed + 1
    else
      failed := failed + 1
      IO.println msg
  return (passed, failed)

def main (args : List String) : IO UInt32 := do
  let goldenRoot : System.FilePath :=
    match args with
    | p :: _ => p
    | [] => "../server/ai-responses-golden-files"
  let entries ← goldenRoot.readDir
  let dirs := (entries.toList.map (·.path)).mergeSort (fun a b => a.toString < b.toString)
  let mut passed := 0
  let mut failed := 0
  for d in dirs do
    if (← d.isDir) then
      let (ok, msg) ← runGoldenCase d
      if ok then
        passed := passed + 1
      else
        failed := failed + 1
        IO.println msg
  let (uPass, uFail) ← runUnitTests
  IO.println s!"Golden tests: {passed} passed, {failed} failed (total {passed + failed})"
  IO.println s!"Unit tests:   {uPass} passed, {uFail} failed (total {uPass + uFail})"
  return if failed == 0 && uFail == 0 && passed > 0 then 0 else 1
