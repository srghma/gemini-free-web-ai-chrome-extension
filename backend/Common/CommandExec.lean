module

public import Lean.Data.Json
public import AiResponseParser
public import Common.Exec

@[expose] public section

namespace Common

open AiResponseParser
open AiResponseParser.KnownCodeLanguages

/-- Canonical item extracted from `AiResponseParser.parseResponse`. -/
inductive ExtractedItem where
  | command (cmd : ToolCommand)
  | unsupportedTool (err : UnsupportedToolCommand)
  | parseError (err : ErroredSegment)
  deriving BEq

/-- Extract executable commands, unsupported tool errors, and parse errors in document order. -/
def extractExecutableItems (res : ParseResult) : List ExtractedItem :=
  res.flatMap fun
    | .error err => [.parseError err]
    | .ok (.command cmd) => [.command (.core cmd)]
    | .ok (.toolCalls cmds) =>
      cmds.toList.map fun
        | .ok tc => .command tc
        | .error err => .unsupportedTool err
    | .ok _ => []

/-- Human-readable label for a `ToolCommand` (`python`, `write`, `cd`, `delete`, etc.). -/
def toolCommandLabel : ToolCommand → String
  | .core (.execute lang _ _) => toString lang
  | .core (.write _ _ _) => "write"
  | .core (.cd _) => "cd"
  | .core (.delete _) => "delete"
  | .ailib cmd =>
    match cmd with
    | .showLines .. => "read_file"
    | .showMatch .. => "show_match"
    | .findLines .. => "find_lines"
    | .findLine .. => "find_line"
    | .replaceLines .. => "replace_lines"
    | .removeLines .. => "remove_lines"
    | .rm _ => "delete"
    | .replaceBetween .. => "replace_between"
    | .replaceText .. => "replace_text"
    | .ensureText .. => "ensure_text"
    | .replaceRegex .. => "replace_regex"
    | .insertBefore .. => "insert_before"
    | .insertAfter .. => "insert_after"
    | .writeNewFile .. => "write"
    | .run .. => "bash"
    | .git .. | .gitBranch | .gitRev _ | .gitIsClean | .gitIsAncestor .. => "git"
    | .rg .. => "rg"
    | .fd .. => "fd"
    | .gh .. => "gh"
    | .cargoTest .. => "cargo_test"
    | .cargoBuild .. => "cargo_build"
    | .cargoCheck .. => "cargo_check"
    | .cargoClippy .. => "cargo_clippy"
    | .rustfmtCheck .. => "rustfmt_check"
    | .patchelfGui .. => "patchelf_gui"
    | .leanBeamEnsure .. => "lean_beam_ensure"
    | .leanBeamStop .. => "lean_beam_stop"
    | .leanBeam .. => "lean_beam"
    | .leanLsp .. => "lean_lsp"
    | .groqChat .. => "groq_chat"
    | .groqAgent .. => "groq_agent"

/-- Timeout in seconds for a `ToolCommand` (used for progress display). -/
def toolCommandTimeoutSec : ToolCommand → Nat
  | .core (.execute _ _ timeout) => timeout.minutes * 60
  | .core (.write ..) | .core (.cd _) | .core (.delete _) => 60
  | .ailib cmd =>
    match cmd with
    | .run _ timeout .. => timeout.minutes * 60
    | .leanBeamEnsure _ timeoutSec => timeoutSec
    | .leanLsp _ _ _ timeoutSec => timeoutSec
    | .groqAgent _ _ _ _ timeoutSec => timeoutSec
    | .cargoBuild .. => 900
    | .cargoTest .. | .cargoCheck .. | .cargoClippy .. => 600
    | .groqChat .. => 300
    | .showLines .. | .showMatch .. | .findLines .. | .findLine ..
    | .replaceLines .. | .removeLines .. | .rm _ | .replaceBetween ..
    | .replaceText .. | .ensureText .. | .replaceRegex ..
    | .insertBefore .. | .insertAfter .. | .writeNewFile ..
    | .git .. | .gitBranch | .gitRev _ | .gitIsClean | .gitIsAncestor ..
    | .rg .. | .fd .. | .gh .. | .rustfmtCheck .. | .patchelfGui ..
    | .leanBeamStop .. | .leanBeam .. => 60

/-- Target file/dir path if applicable. -/
def toolCommandPath : ToolCommand → String
  | .core (.write p ..) => toString p
  | .core (.cd p) => toString p
  | .core (.delete p) => toString p
  | .core (.execute ..) => ""
  | .ailib cmd =>
    match cmd with
    | .showLines p .. | .showMatch p .. | .findLines p .. | .findLine p ..
    | .replaceLines p .. | .removeLines p .. | .rm p | .replaceBetween p ..
    | .replaceText p .. | .ensureText p .. | .replaceRegex p ..
    | .insertBefore p .. | .insertAfter p .. | .writeNewFile p ..
    | .patchelfGui p | .leanBeamEnsure p .. | .leanBeamStop p | .leanBeam _ p ..
    | .leanLsp _ _ p _ => toString p
    | .groqAgent _ _ (some p) .. => toString p
    | .run .. | .git .. | .gitBranch | .gitRev _ | .gitIsClean | .gitIsAncestor ..
    | .rg .. | .fd .. | .gh .. | .cargoTest .. | .cargoBuild .. | .cargoCheck ..
    | .cargoClippy .. | .rustfmtCheck .. | .groqChat .. | .groqAgent _ _ none .. => ""

def okResult (stdout : String) : ExecResult :=
  { exitCode := 0, timedOut := false, cancelled := false, stdout := stdout, stderr := "" }

def errResult (stderr : String) : ExecResult :=
  { exitCode := 1, timedOut := false, cancelled := false, stdout := "", stderr := stderr }

def pyStr (s : String) : String :=
  (Lean.Json.str s).compress

def pyBool (b : Bool) : String :=
  if b then "True" else "False"

def pyOptStr : Option String → String
  | none => "None"
  | some s => pyStr s

def pyOptBool : Option Bool → String
  | none => "None"
  | some b => pyBool b

def pyStrList (xs : List String) : String :=
  "[" ++ ", ".intercalate (xs.map pyStr) ++ "]"

def readFileLines (cwd : System.FilePath) (path : ValidFilePath) :
    IO (Except String (System.FilePath × Array String)) := do
  let resolved ← resolvePath cwd (toString path)
  if !(← resolved.pathExists) then
    return .error s!"File not found: {resolved}"
  if ← resolved.isDir then
    return .error s!"Target path is a directory: {resolved}"
  let lines ← IO.FS.lines resolved
  return .ok (resolved, lines)

def execShowLines (cwd : System.FilePath) (path : ValidFilePath)
    (fromLine toLine : Nat) (numbered : Bool) : IO ExecResult := do
  match ← readFileLines cwd path with
  | .error e => return errResult e
  | .ok (resolved, lines) =>
    if lines.isEmpty then
      return okResult s!"[{resolved}:1..0]\n"
    let start1 := max 1 fromLine
    let end1 := if toLine == 0 then lines.size else min toLine lines.size
    if start1 > end1 then
      return okResult s!"[{resolved}:{start1}..{end1}]\n"
    let mut out : Array String := #[s!"[{resolved}:{start1}..{end1}]"]
    have hEnd : end1 ≤ lines.size := by
      simp only [end1]
      split
      · exact Nat.le_refl _
      · exact Nat.min_le_right _ _
    for hRange : i in [start1 - 1 : end1] do
      let line := lines[i]'(by
        have hUpper : i < end1 := by simpa using hRange.upper
        omega)
      if numbered then
        out := out.push s!"{i + 1}: {line}"
      else
        out := out.push line
    return okResult ("\n".intercalate out.toList ++ "\n")

def execFindLines (cwd : System.FilePath) (path : ValidFilePath)
    (pattern : String) (unique? : Option Bool) : IO ExecResult := do
  match ← readFileLines cwd path with
  | .error e => return errResult e
  | .ok (resolved, lines) =>
    let mut hits : Array Nat := #[]
    for hi : i in [:lines.size] do
      if (lines[i]'(hi.upper)).contains pattern then
        hits := hits.push (i + 1)
    match unique? with
    | none =>
      return okResult (String.intercalate ", " (hits.toList.map toString) ++ "\n")
    | some unique =>
      if hits.isEmpty then
        return errResult s!"Pattern not found in {resolved}: {pattern}"
      if unique && hits.size > 1 then
        return errResult s!"Pattern matched {hits.size} lines in {resolved} (expected unique): {hits.toList}"
      match hits[0]? with
      | some hit => return okResult s!"{hit}\n"
      | none => return errResult s!"Pattern not found in {resolved}: {pattern}"

def execShowMatch (cwd : System.FilePath) (path : ValidFilePath)
    (pattern : String) (before after : Nat) (numbered : Bool) : IO ExecResult := do
  match ← readFileLines cwd path with
  | .error e => return errResult e
  | .ok (resolved, lines) =>
    let mut out : Array String := #[]
    for hi : i in [:lines.size] do
      if (lines[i]'(hi.upper)).contains pattern then
        let lo := i - min i before
        let hi := min (i + after + 1) lines.size
        out := out.push s!"[{resolved}:{lo + 1}..{hi}]"
        have hEnd : hi ≤ lines.size := Nat.min_le_right _ _
        for hj : j in [lo : hi] do
          let line := lines[j]'(by
            have hUpper : j < hi := by simpa using hj.upper
            omega)
          out := out.push (if numbered then s!"{j + 1}: {line}" else line)
    if out.isEmpty then
      return errResult s!"Pattern not found in {resolved}: {pattern}"
    return okResult ("\n".intercalate out.toList ++ "\n")

def execReplaceOrRemoveLines (cwd : System.FilePath) (path : ValidFilePath)
    (fromLine toLine : Nat) (newText? : Option String)
    (expectStart? expectEnd? : Option String) : IO ExecResult := do
  match ← readFileLines cwd path with
  | .error e => return errResult e
  | .ok (resolved, lines) =>
    if hRange : 0 < fromLine ∧ fromLine ≤ toLine ∧ toLine ≤ lines.size then
      let startIdx := fromLine - 1
      let endIdx := toLine - 1
      if let some exp := expectStart? then
        if !(lines[startIdx]'(by omega)).contains exp then
          return errResult s!"expect_start mismatch at line {fromLine}: got {repr (lines[startIdx]'(by omega))}"
      if let some exp := expectEnd? then
        if !(lines[endIdx]'(by omega)).contains exp then
          return errResult s!"expect_end mismatch at line {toLine}: got {repr (lines[endIdx]'(by omega))}"
      let before := lines[:startIdx].toArray
      let after := lines[toLine:].toArray
      let mid : Array String := match newText? with
        | none => #[]
        | some txt =>
          if txt.isEmpty then #[]
          else (txt.splitOn "\n").toArray
      let updated := "\n".intercalate (before ++ mid ++ after).toList ++ "\n"
      IO.FS.writeFile resolved updated
      let verb := if newText?.isSome then "Replaced" else "Removed"
      return okResult s!"{verb} lines {fromLine}..{toLine} in {resolved}"
    else
      return errResult s!"Invalid line range {fromLine}..{toLine} for {resolved} ({lines.size} lines)"

def execReplaceText (cwd : System.FilePath) (path : ValidFilePath)
    (old new : String) (count : Nat) (ensure : Bool) : IO ExecResult := do
  let resolved ← resolvePath cwd (toString path)
  if !(← resolved.pathExists) then
    return errResult s!"File not found: {resolved}"
  let content ← IO.FS.readFile resolved
  if !content.contains old then
    if ensure && content.contains new then
      return okResult s!"UNCHANGED (already ensured): {resolved}"
    return errResult s!"Pattern not found in {resolved}"
  let parts := content.splitOn old
  let occurrences := parts.length - 1
  if count != 0 && occurrences > count then
    return errResult s!"Found {occurrences} occurrences in {resolved}, expected at most {count}"
  let updated := new.intercalate parts
  IO.FS.writeFile resolved updated
  return okResult s!"Updated {resolved} ({occurrences} replacement(s))"

def execReplaceBetween (cwd : System.FilePath) (path : ValidFilePath)
    (startAnchor endAnchor newText : String) (inclusive : Bool) : IO ExecResult := do
  let resolved ← resolvePath cwd (toString path)
  if !(← resolved.pathExists) then
    return errResult s!"File not found: {resolved}"
  let content ← IO.FS.readFile resolved
  let sParts := content.splitOn startAnchor
  if sParts.length < 2 then
    return errResult s!"start_anchor not found in {resolved}"
  let prefixPart := sParts.head!
  let afterStart := startAnchor.intercalate sParts.tail!
  let eParts := afterStart.splitOn endAnchor
  if eParts.length < 2 then
    return errResult s!"end_anchor not found after start_anchor in {resolved}"
  let suffixPart := endAnchor.intercalate eParts.tail!
  let updated :=
    if inclusive then prefixPart ++ newText ++ suffixPart
    else prefixPart ++ startAnchor ++ newText ++ endAnchor ++ suffixPart
  IO.FS.writeFile resolved updated
  return okResult s!"Replaced between anchors in {resolved}"

def execInsertRelative (cwd : System.FilePath) (path : ValidFilePath)
    (anchor text : String) (before : Bool) : IO ExecResult := do
  let resolved ← resolvePath cwd (toString path)
  if !(← resolved.pathExists) then
    return errResult s!"File not found: {resolved}"
  let content ← IO.FS.readFile resolved
  let parts := content.splitOn anchor
  if parts.length < 2 then
    return errResult s!"Anchor not found in {resolved}"
  let prefixPart := parts.head!
  let suffixPart := anchor.intercalate parts.tail!
  let updated :=
    if before then prefixPart ++ text ++ anchor ++ suffixPart
    else prefixPart ++ anchor ++ text ++ suffixPart
  IO.FS.writeFile resolved updated
  return okResult s!"Inserted {if before then "before" else "after"} anchor in {resolved}"

def runAilibPy (label pyStmt : String) (returnsRcTuple : Bool)
    (cwd : System.FilePath) (timeoutMs : Nat)
    (cancelToken? : Option CancelToken) (dryRun : Bool)
    (onOut : Option (String → IO Unit)) (onErr : Option (String → IO Unit)) :
    IO (ExecResult × Option System.FilePath) := do
  if dryRun then
    return (okResult s!"[DRY-RUN] {label}", none)
  let script :=
    if returnsRcTuple then
      s!"res = {pyStmt}\nrc = res[0] if isinstance(res, tuple) else 0\nif rc != 0:\n    sys.exit(rc)\n"
    else
      s!"res = {pyStmt}\nif res is not None:\n    print(res)\n"
  let r ← runCodeForLang .python script cwd.toString timeoutMs cancelToken? onOut onErr
  return (r, none)

/-- Execute a typed `AiResponseParser.Command` against `cwd`, returning `(ExecResult, newCwd?)`. -/
def runCommand (cmd : AiResponseParser.Command) (cwd : System.FilePath)
    (cancelToken? : Option CancelToken := none) (dryRun : Bool := false)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath) := do
  match cmd with
  | .cd path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return (okResult s!"[DRY-RUN] CD {target}", some target)
    match ← execCd cwd (toString path) with
    | .ok resolved =>
      return (okResult s!"CD {resolved}", some resolved)
    | .error msg =>
      return (errResult s!"CD failed: {msg}", none)
  | .write path code _ =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return (okResult s!"[DRY-RUN] WRITE {target}", none)
    let r ← execWriteFile cwd (toString path) (toString code)
    return (r, none)
  | .delete path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then
      return (okResult s!"[DRY-RUN] DELETE {target}", none)
    let r ← execDeleteFile cwd (toString path)
    return (r, none)
  | .execute lang code timeout =>
    if dryRun then
      return (okResult s!"[DRY-RUN] EXECUTE {lang}", none)
    let r ← runCodeForLang lang (toString code) cwd.toString (timeout.minutes * 60 * 1000)
      cancelToken? onOut onErr
    return (r, none)

/-- Execute a typed `AiResponseParser.AilibCommand` against `cwd`, exhaustively covering all variants. -/
def runAilibCommand (cmd : AilibCommand) (cwd : System.FilePath)
    (cancelToken? : Option CancelToken := none) (dryRun : Bool := false)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath) := do
  match cmd with
  | .showLines path fromLine toLine numbered =>
    if dryRun then return (okResult s!"[DRY-RUN] show_lines {path}", none)
    return (← execShowLines cwd path fromLine toLine numbered, none)
  | .showMatch path pattern before after regex numbered =>
    if regex then
      let stmt := s!"ailib.show_match({pyStr (toString path)}, {pyStr pattern.toString}, before={before}, after={after}, regex=True, numbered={pyBool numbered})"
      runAilibPy s!"show_match {path}" stmt false cwd 60000 cancelToken? dryRun onOut onErr
    else
      if dryRun then return (okResult s!"[DRY-RUN] show_match {path}", none)
      return (← execShowMatch cwd path pattern.toString before after numbered, none)
  | .findLines path pattern regex =>
    if regex then
      let stmt := s!"ailib.find_lines({pyStr (toString path)}, {pyStr pattern.toString}, regex=True)"
      runAilibPy s!"find_lines {path}" stmt false cwd 60000 cancelToken? dryRun onOut onErr
    else
      if dryRun then return (okResult s!"[DRY-RUN] find_lines {path}", none)
      return (← execFindLines cwd path pattern.toString none, none)
  | .findLine path pattern regex unique =>
    if regex then
      let stmt := s!"ailib.find_line({pyStr (toString path)}, {pyStr pattern.toString}, regex=True, unique={pyBool unique})"
      runAilibPy s!"find_line {path}" stmt false cwd 60000 cancelToken? dryRun onOut onErr
    else
      if dryRun then return (okResult s!"[DRY-RUN] find_line {path}", none)
      return (← execFindLines cwd path pattern.toString (some unique), none)
  | .replaceLines path fromLine toLine newText expectStart expectEnd =>
    if dryRun then return (okResult s!"[DRY-RUN] replace_lines {path}", none)
    return (← execReplaceOrRemoveLines cwd path fromLine toLine (some newText) expectStart expectEnd, none)
  | .removeLines path fromLine toLine expectStart expectEnd =>
    if dryRun then return (okResult s!"[DRY-RUN] remove_lines {path}", none)
    return (← execReplaceOrRemoveLines cwd path fromLine toLine none expectStart expectEnd, none)
  | .rm path =>
    let target ← resolvePath cwd (toString path)
    if dryRun then return (okResult s!"[DRY-RUN] DELETE {target}", none)
    return (← execDeleteFile cwd (toString path), none)
  | .replaceBetween path startAnchor endAnchor newText inclusive =>
    if dryRun then return (okResult s!"[DRY-RUN] replace_between {path}", none)
    return (← execReplaceBetween cwd path startAnchor.toString endAnchor.toString newText inclusive, none)
  | .replaceText path old new count =>
    if dryRun then return (okResult s!"[DRY-RUN] replace_text {path}", none)
    return (← execReplaceText cwd path old.toString new count false, none)
  | .ensureText path old new count =>
    if dryRun then return (okResult s!"[DRY-RUN] ensure_text {path}", none)
    return (← execReplaceText cwd path old.toString new count true, none)
  | .replaceRegex path pattern repl count =>
    let stmt := s!"ailib.replace_regex({pyStr (toString path)}, {pyStr pattern.toString}, {pyStr repl}, count={count})"
    runAilibPy s!"replace_regex {path}" stmt false cwd 60000 cancelToken? dryRun onOut onErr
  | .insertBefore path anchor text =>
    if dryRun then return (okResult s!"[DRY-RUN] insert_before {path}", none)
    return (← execInsertRelative cwd path anchor.toString text.toString true, none)
  | .insertAfter path anchor text =>
    if dryRun then return (okResult s!"[DRY-RUN] insert_after {path}", none)
    return (← execInsertRelative cwd path anchor.toString text.toString false, none)
  | .writeNewFile path content skipIfExists =>
    let target ← resolvePath cwd (toString path)
    if dryRun then return (okResult s!"[DRY-RUN] WRITE {target}", none)
    if skipIfExists && (← target.pathExists) then
      return (okResult s!"SKIPPED (exists): {target}", none)
    return (← execWriteFile cwd (toString path) content, none)
  | .run cmdStr timeout _ _ _ _ =>
    if dryRun then return (okResult s!"[DRY-RUN] RUN {cmdStr.toString}", none)
    let r ← runCodeForLang .bash cmdStr.toString cwd.toString (timeout.minutes * 60 * 1000) cancelToken? onOut onErr
    return (r, none)
  | .git args tail check rtk quiet =>
    let stmt := s!"ailib.git(*{pyStrList args}, tail={tail}, check={pyBool check}, rtk={pyOptBool rtk}, quiet={pyBool quiet})"
    runAilibPy "git" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .gitBranch =>
    if dryRun then return (okResult "[DRY-RUN] git_branch", none)
    return (← runProcess "git" #["rev-parse", "--abbrev-ref", "HEAD"] cwd.toString 30000 cancelToken? onOut onErr, none)
  | .gitRev ref =>
    if dryRun then return (okResult s!"[DRY-RUN] git_rev {ref.toString}", none)
    return (← runProcess "git" #["rev-parse", ref.toString] cwd.toString 30000 cancelToken? onOut onErr, none)
  | .gitIsClean =>
    if dryRun then return (okResult "[DRY-RUN] git_is_clean", none)
    let r ← runProcess "git" #["status", "--porcelain"] cwd.toString 30000 cancelToken? onOut onErr
    let clean := r.exitCode == 0 && r.stdout.trimAscii.isEmpty
    return ({ r with stdout := if clean then "true\n" else "false\n" }, none)
  | .gitIsAncestor anc desc =>
    if dryRun then return (okResult s!"[DRY-RUN] git_is_ancestor {anc.toString} {desc.toString}", none)
    let r ← runProcess "git" #["merge-base", "--is-ancestor", anc.toString, desc.toString] cwd.toString 30000 cancelToken? onOut onErr
    return ({ r with exitCode := 0, stdout := if r.exitCode == 0 then "true\n" else "false\n" }, none)
  | .rg args tail check =>
    let stmt := s!"ailib.rg(*{pyStrList args}, tail={tail}, check={pyBool check})"
    runAilibPy "rg" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .fd args tail check =>
    let stmt := s!"ailib.fd(*{pyStrList args}, tail={tail}, check={pyBool check})"
    runAilibPy "fd" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .gh args tail check rtk jsonOut =>
    let stmt := s!"ailib.gh(*{pyStrList args}, tail={tail}, check={pyBool check}, rtk={pyOptBool rtk}, json_out={pyBool jsonOut})"
    runAilibPy "gh" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .cargoTest packages extra =>
    let stmt := s!"ailib.cargo_test({pyStrList packages}, extra={pyStrList extra})"
    runAilibPy "cargo_test" stmt true cwd 600000 cancelToken? dryRun onOut onErr
  | .cargoBuild release packages extra =>
    let stmt := s!"ailib.cargo_build(release={pyBool release}, packages={pyStrList packages}, extra={pyStrList extra})"
    runAilibPy "cargo_build" stmt true cwd 900000 cancelToken? dryRun onOut onErr
  | .cargoCheck packages extra =>
    let stmt := s!"ailib.cargo_check({pyStrList packages}, extra={pyStrList extra})"
    runAilibPy "cargo_check" stmt true cwd 600000 cancelToken? dryRun onOut onErr
  | .cargoClippy packages extra =>
    let stmt := s!"ailib.cargo_clippy({pyStrList packages}, extra={pyStrList extra})"
    runAilibPy "cargo_clippy" stmt true cwd 600000 cancelToken? dryRun onOut onErr
  | .rustfmtCheck paths =>
    let stmt := s!"ailib.rustfmt_check(*{pyStrList (paths.map toString)})"
    runAilibPy "rustfmt_check" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .patchelfGui binary =>
    let stmt := s!"ailib.patchelf_gui({pyStr (toString binary)})"
    runAilibPy "patchelf_gui" stmt false cwd 60000 cancelToken? dryRun onOut onErr
  | .leanBeamEnsure root timeoutSec =>
    let stmt := s!"ailib.lean_beam_ensure(root={pyStr (toString root)}, timeout={timeoutSec})"
    runAilibPy "lean_beam_ensure" stmt false cwd (timeoutSec * 1000) cancelToken? dryRun onOut onErr
  | .leanBeamStop root =>
    let stmt := s!"ailib.lean_beam_stop(root={pyStr (toString root)})"
    runAilibPy "lean_beam_stop" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .leanBeam args root tail check =>
    let stmt := s!"ailib.lean_beam(*{pyStrList args}, root={pyStr (toString root)}, tail={tail}, check={pyBool check})"
    runAilibPy "lean_beam" stmt true cwd 60000 cancelToken? dryRun onOut onErr
  | .leanLsp tool argumentsJson root timeoutSec =>
    let argsExpr := match argumentsJson with
      | none => "None"
      | some raw => s!"__import__('json').loads({pyStr raw})"
    let stmt := s!"ailib.lean_lsp(tool={pyOptStr (tool.map (·.toString))}, arguments={argsExpr}, root={pyStr (toString root)}, timeout={timeoutSec})"
    runAilibPy "lean_lsp" stmt true cwd (timeoutSec * 1000) cancelToken? dryRun onOut onErr
  | .groqChat prompt model maxTokens =>
    let msgsExpr := (Lean.Json.arr #[Lean.Json.mkObj [("role", .str "user"), ("content", .str prompt.toString)]]).compress
    let stmt := s!"ailib.groq_chat({msgsExpr}, model={pyOptStr (model.map (·.toString))}, max_tokens={maxTokens})"
    runAilibPy "groq_chat" stmt false cwd 300000 cancelToken? dryRun onOut onErr
  | .groqAgent task model cwdOpt maxSteps cmdTimeout =>
    let stmt := s!"ailib.groq_agent({pyStr task.toString}, model={pyOptStr (model.map (·.toString))}, cwd={pyOptStr (cwdOpt.map toString)}, max_steps={maxSteps}, command_timeout={cmdTimeout})"
    runAilibPy "groq_agent" stmt false cwd (cmdTimeout * 1000) cancelToken? dryRun onOut onErr

/-- Execute a `ToolCommand` (`.core` or `.ailib`) against `cwd`, returning `(ExecResult, newCwd?)`. -/
def runToolCommand (tc : ToolCommand) (cwd : System.FilePath)
    (cancelToken? : Option CancelToken := none) (dryRun : Bool := false)
    (onOut : Option (String → IO Unit) := none)
    (onErr : Option (String → IO Unit) := none) : IO (ExecResult × Option System.FilePath) := do
  match tc with
  | .core cmd => runCommand cmd cwd cancelToken? dryRun onOut onErr
  | .ailib cmd => runAilibCommand cmd cwd cancelToken? dryRun onOut onErr

end Common
