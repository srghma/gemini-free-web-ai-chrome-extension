import Lean.Data.Json
import Std.Data.HashMap
import NonEmpty.String.Basic
import NonEmpty.StringSlice.Basic
import NonEmpty.ListCorrectByConstruction.Basic
import Codec
import JsonCodec
import NonEmptyExtra
import AiResponseParser.Types
import AiResponseParser.Types.FromString
import AiResponseParser.Types.ToString
import AiResponseParser.StringUtils
import AiResponseParser.JsonToolProviders
import LenientJsonParser

namespace AiResponseParser

open Lean
open NonEmpty.String
open NonEmpty.StringSlice
open NonEmpty.ListCorrectByConstruction
open KnownCodeLanguages
open JsonCodec
open NonEmptyExtra
open LenientJsonParser

private def nesSlice (s : String) (h : s.toSlice.isEmpty = false := by decide) :
    NonEmptyStringSlice :=
  ⟨s.toSlice, h⟩

private def nesStr (s : String) (h : s ≠ "" := by decide) : NonEmptyString :=
  ⟨s, h⟩

private def argsPath (base : JsonPath) : JsonPath :=
  base ++ [.key (nesSlice "arguments")]

-- ============================================================
-- Domain argument JsonCodecs
-- ============================================================

private def codeSliceCodec : JsonCodec.JsonCodec NonEmptyStringSlice :=
  Codec.codec'
    (fun j => match j with
      | .str s =>
        match NonEmptyStringSlice.fromString? s with
        | some v => .ok v
        | none => .error (.named "EmptyCode" (.unexpectedValue j))
      | _ => .error (.typeMismatch "String"))
    (fun v => .str v.toString)

private def validPathArgCodec : JsonCodec.JsonCodec ValidFilePath :=
  Codec.codec'
    (fun j => match j with
      | .str s =>
        match ValidFilePath.fromString? s with
        | some vp => .ok vp
        | none => .error (.named "InvalidFilePath" (.unexpectedValue (.str s)))
      | _ => .error (.typeMismatch "String"))
    (fun vp => .str vp.toString)
private def propAliasDefaultPath (canonicalKey : String) (aliases : List String)
    (defaultStr : String) : JPropCodec ValidFilePath where
  decode j := do
    match ← (propAliasOptional canonicalKey aliases validPathArgCodec).decode j with
    | some vp => return vp
    | none =>
      match ValidFilePath.fromString? defaultStr with
      | some vp => return vp
      | none => .error (.atKey canonicalKey (.named "InvalidFilePath" (.unexpectedValue (.str defaultStr))))
  encode vp := ([(canonicalKey, .str vp.toString)], vp)


private def timeoutArgCodec : JsonCodec.JsonCodec ValidMinutesDuration :=
  Codec.codec'
    (fun j => match j with
      | .str s =>
        match ValidMinutesDuration.parse? s with
        | some vd => .ok vd
        | none => .error (.named "InvalidTimeout" (.unexpectedValue (.str s)))
      | _ => .error (.typeMismatch "String"))
    (fun vd => .str (toString vd))

private def maybeLangArgCodec : JsonCodec.JsonCodec MaybeLang :=
  Codec.dimap (fun ml => ml.toSlice.copy) (fun s => MaybeLang.ofSlice s.trimAscii.copy.toLower.toSlice) JsonCodec.string

private def compressedJsonStringCodec : JsonCodec.JsonCodec String :=
  Codec.codec'
    (fun j => .ok j.compress)
    (fun s => (parseJsonSafe s).getD (.str s))

-- ============================================================
-- JsonDecodeError -> UnsupportedToolCommand mapping
-- ============================================================

private def extractUnexpectedStr : JsonDecodeError → String.Slice
  | .unexpectedValue (.str s) => s.toSlice
  | .named _ inner => extractUnexpectedStr inner
  | _ => "".toSlice

private def decodeErrToUnsupported
    (base : JsonPath) (rawName : String.Slice) (err : JsonDecodeError) :
    UnsupportedToolCommand :=
  let rec go (curPath : JsonPath) (lastKey : Option NonEmptyStringSlice) :
      JsonDecodeError → UnsupportedToolCommand
    | .typeMismatch "Object" =>
      if lastKey.isNone then
        { path := curPath, name := rawName, reason := .malformedArguments }
      else
        let arg := lastKey.getD (nesSlice "arguments")
        { path := curPath, name := rawName, reason := .invalidArgument arg (nesSlice "Object") }
    | .atKey k .missingValue =>
      let kNes := (NonEmptyStringSlice.fromString? k).getD (nesSlice "argument")
      { path := curPath, name := rawName, reason := .missingArgument kNes }
    | .atKey k inner =>
      let nextPath := match NonEmptyStringSlice.fromString? k with
        | some kNes => curPath ++ [.key kNes]
        | none => curPath
      let nextKey := NonEmptyStringSlice.fromString? k <|> lastKey
      go nextPath nextKey inner
    | .atIndex idx inner =>
      go (curPath ++ [.index idx]) lastKey inner
    | .named "EmptyCode" _ =>
      { path := curPath, name := rawName, reason := .emptyCode }
    | .named "InvalidFilePath" inner =>
      { path := curPath, name := rawName, reason := .invalidFilePath (extractUnexpectedStr inner) }
    | .named "InvalidTimeout" _ =>
      let arg := lastKey.getD (nesSlice "timeout")
      { path := curPath, name := rawName
        reason := .invalidArgument arg (nesSlice "duration between 1m and 1440m") }
    | .named _ inner =>
      go curPath lastKey inner
    | .typeMismatch expected =>
      let arg := lastKey.getD (nesSlice "arguments")
      let exp := (NonEmptyStringSlice.fromString? expected).getD (nesSlice "valid value")
      { path := curPath, name := rawName, reason := .invalidArgument arg exp }
    | .unexpectedValue _ =>
      let arg := lastKey.getD (nesSlice "arguments")
      { path := curPath, name := rawName, reason := .invalidArgument arg (nesSlice "valid value") }
    | .missingValue =>
      let arg := lastKey.getD (nesSlice "arguments")
      { path := curPath, name := rawName, reason := .missingArgument arg }
  go (argsPath base) none err

-- ============================================================
-- Shared alias key lists
-- ============================================================

private def pathKeys : List String := ["file_path", "filepath", "file", "target_file"]
private def allPathKeys : List String := "path" :: pathKeys
private def writeContentKeys : List String := ["text", "data", "contents"]
private def cdPathKeys : List String := ["dir", "directory", "target"]
private def listPathKeys : List String := ["dir_path", "directory", "dir", "target", "target_directory"]
private def editOldKeys : List String := ["old_string", "old_str", "old_text", "search", "target_content", "TargetContent"]
private def editNewKeys : List String := ["new_string", "new_str", "new_text", "replace", "replacement_content", "ReplacementContent"]
private def patternKeys : List String := ["query", "regex", "glob", "text"]

-- ============================================================
-- Declarative tool argument decoders using JsonCodec
-- ============================================================

private abbrev ToolArgsDecoder := Json → Except JsonDecodeError ToolCommand

private def execToolDecoder (lang : ExecutableByServerCodeLang)
    (reqKey : String) (aliases : List String) : ToolArgsDecoder := fun args => do
  let code ← (propAlias reqKey aliases codeSliceCodec).decode args
  let timeout ← (propAliasDefault "timeout" [] ValidMinutesDuration.default1h timeoutArgCodec).decode args
  return .core (.execute lang code timeout)

private def writeToolDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let content ← (propAlias "content" writeContentKeys codeSliceCodec).decode args
  let lang ← (propAliasDefaultTry "language" ["lang"] (.known (.nonExecutable .text)) maybeLangArgCodec).decode args
  return .core (.write vp content lang)

private def deleteToolDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  return .core (.delete vp)

private def cdToolDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" cdPathKeys validPathArgCodec).decode args
  return .core (.cd vp)

private def readToolDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let fromL ← (propAliasDefaultTry "from_line" ["offset", "start_line"] 1 JsonCodec.nat).decode args
  let toL? ← (propOptionalFirst ["to_line", "end_line"] JsonCodec.nat).decode args
  let limit? ← (propOptionalFirst ["limit"] JsonCodec.nat).decode args
  let toL := match toL? with
    | some e => e
    | none => match limit? with | some lim => fromL + lim - 1 | none => 0
  let numbered ← (propAliasDefaultTry "numbered" [] false JsonCodec.boolean).decode args
  return .ailib (.showLines vp fromL toL numbered)

private def showMatchDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let pat ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let bef ← (propAliasDefaultTry "before" [] 2 JsonCodec.nat).decode args
  let aft ← (propAliasDefaultTry "after" [] 10 JsonCodec.nat).decode args
  let rx ← (propAliasDefaultTry "regex" [] false JsonCodec.boolean).decode args
  let num ← (propAliasDefaultTry "numbered" [] false JsonCodec.boolean).decode args
  return .ailib (.showMatch vp pat bef aft rx num)

private def findLinesDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let pat ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let rx ← (propAliasDefaultTry "regex" [] false JsonCodec.boolean).decode args
  return .ailib (.findLines vp pat rx)

private def findLineDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let pat ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let rx ← (propAliasDefaultTry "regex" [] false JsonCodec.boolean).decode args
  let uniq ← (propAliasDefaultTry "unique" [] true JsonCodec.boolean).decode args
  return .ailib (.findLine vp pat rx uniq)

private def replaceLinesDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let fl ← (propAlias "from_line" [] JsonCodec.nat).decode args
  let tl ← (propAlias "to_line" [] JsonCodec.nat).decode args
  let nt ← (propAlias "new_text" ["new", "content"] JsonCodec.string).decode args
  let es ← (propOptionalFirst ["expect_start"] JsonCodec.string).decode args
  let ee ← (propOptionalFirst ["expect_end"] JsonCodec.string).decode args
  return .ailib (.replaceLines vp fl tl nt es ee)

private def removeLinesDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let fl ← (propAlias "from_line" [] JsonCodec.nat).decode args
  let tl ← (propAlias "to_line" [] JsonCodec.nat).decode args
  let es ← (propOptionalFirst ["expect_start"] JsonCodec.string).decode args
  let ee ← (propOptionalFirst ["expect_end"] JsonCodec.string).decode args
  return .ailib (.removeLines vp fl tl es ee)

private def rmDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  return .ailib (.rm vp)

private def replaceBetweenDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let sa ← (propAlias "start_anchor" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  let ea ← (propAlias "end_anchor" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  let nt ← (propAlias "new_text" ["new", "content"] JsonCodec.string).decode args
  let incl ← (propAliasDefaultTry "inclusive" [] true JsonCodec.boolean).decode args
  return .ailib (.replaceBetween vp sa ea nt incl)

private def editToolDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let oldNes ← (propAlias "old" editOldKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let newTxt ← (propAlias "new" editNewKeys JsonCodec.string).decode args
  let cnt? ← (propOptionalFirst ["count"] JsonCodec.nat).decode args
  let repAll ← (propAliasDefaultTry "replace_all" ["replaceAll"] false JsonCodec.boolean).decode args
  let cnt := cnt?.getD (if repAll then 0 else 1)
  return .ailib (.replaceText vp oldNes newTxt cnt)

private def ensureTextDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let oldNes ← (propAlias "old" editOldKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let newTxt ← (propAlias "new" editNewKeys JsonCodec.string).decode args
  let cnt ← (propAliasDefaultTry "count" [] 1 JsonCodec.nat).decode args
  return .ailib (.ensureText vp oldNes newTxt cnt)

private def replaceRegexDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let patNes ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
  let repl ← (propAlias "repl" ["new", "new_text"] JsonCodec.string).decode args
  let cnt ← (propAliasDefaultTry "count" [] 1 JsonCodec.nat).decode args
  return .ailib (.replaceRegex vp patNes repl cnt)

private def insertBeforeDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let anc ← (propAlias "anchor" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  let txt ← (propAlias "text" ["content"] NonEmptyExtra.nonEmptyStringCodec).decode args
  return .ailib (.insertBefore vp anc txt)

private def insertAfterDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let anc ← (propAlias "anchor" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  let txt ← (propAlias "text" ["content"] NonEmptyExtra.nonEmptyStringCodec).decode args
  return .ailib (.insertAfter vp anc txt)

private def writeNewFileDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAlias "path" pathKeys validPathArgCodec).decode args
  let content ← (propAlias "content" writeContentKeys JsonCodec.string).decode args
  let skip ← (propAliasDefaultTry "skip_if_exists" [] false JsonCodec.boolean).decode args
  return .ailib (.writeNewFile vp content skip)

private def runDecoder : ToolArgsDecoder := fun args => do
  let cmdNes ← (propAlias "cmd" ["command"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let tout ← (propAliasDefaultTry "timeout" [] 300 JsonCodec.nat).decode args
  let tail ← (propAliasDefaultTry "tail" [] 30 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  let strip ← (propAliasDefaultTry "strip_ansi" [] true JsonCodec.boolean).decode args
  let quiet ← (propAliasDefaultTry "quiet" [] false JsonCodec.boolean).decode args
  return .ailib (.run cmdNes tout tail chk strip quiet)

private def gitDecoder : ToolArgsDecoder := fun args => do
  let gargs ← (propAlias "args" [] (JsonCodec.list JsonCodec.string)).decode args
  let tail ← (propAliasDefaultTry "tail" [] 30 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  let rtk ← (propOptionalFirst ["rtk"] JsonCodec.boolean).decode args
  let quiet ← (propAliasDefaultTry "quiet" [] false JsonCodec.boolean).decode args
  return .ailib (.git gargs tail chk rtk quiet)

private def gitRevDecoder : ToolArgsDecoder := fun args => do
  let ref ← (propAliasDefaultTry "ref" [] (nesStr "HEAD") NonEmptyExtra.nonEmptyStringCodec).decode args
  return .ailib (.gitRev ref)

private def gitIsAncestorDecoder : ToolArgsDecoder := fun args => do
  let anc ← (propAlias "ancestor" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  let desc ← (propAlias "descendant" [] NonEmptyExtra.nonEmptyStringCodec).decode args
  return .ailib (.gitIsAncestor anc desc)

private def grepDecoder : ToolArgsDecoder := fun args => do
  let tail ← (propAliasDefaultTry "tail" [] 30 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  match ← (propOptionalFirst ["args"] (JsonCodec.list JsonCodec.string)).decode args with
  | some rargs => return .ailib (.rg rargs tail chk)
  | none =>
    let pat ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
    let target ← (propAliasDefaultTry "path" listPathKeys "." JsonCodec.string).decode args
    return .ailib (.rg [pat.toString, target] tail chk)

private def globDecoder : ToolArgsDecoder := fun args => do
  let tail ← (propAliasDefaultTry "tail" [] 30 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  match ← (propOptionalFirst ["args"] (JsonCodec.list JsonCodec.string)).decode args with
  | some fargs => return .ailib (.fd fargs tail chk)
  | none =>
    let pat ← (propAlias "pattern" patternKeys NonEmptyExtra.nonEmptyStringCodec).decode args
    let target ← (propAliasDefaultTry "path" listPathKeys "." JsonCodec.string).decode args
    return .ailib (.fd ["--glob", pat.toString, target] tail chk)

private def listDirDecoder : ToolArgsDecoder := fun args => do
  let target ← (propAliasDefaultTry "path" listPathKeys "." JsonCodec.string).decode args
  return .ailib (.fd ["--max-depth", "1", ".", target] 200 false)

private def ghDecoder : ToolArgsDecoder := fun args => do
  let gargs ← (propAlias "args" [] (JsonCodec.list JsonCodec.string)).decode args
  let tail ← (propAliasDefaultTry "tail" [] 30 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  let rtk ← (propOptionalFirst ["rtk"] JsonCodec.boolean).decode args
  let jo ← (propAliasDefaultTry "json_out" [] false JsonCodec.boolean).decode args
  return .ailib (.gh gargs tail chk rtk jo)

private def cargoTestDecoder : ToolArgsDecoder := fun args => do
  let pkgs ← (propAliasDefaultTry "packages" [] [] (JsonCodec.list JsonCodec.string)).decode args
  let extra ← (propAliasDefaultTry "extra" [] [] (JsonCodec.list JsonCodec.string)).decode args
  return .ailib (.cargoTest pkgs extra)

private def cargoBuildDecoder : ToolArgsDecoder := fun args => do
  let rel ← (propAliasDefaultTry "release" [] true JsonCodec.boolean).decode args
  let pkgs ← (propAliasDefaultTry "packages" [] [] (JsonCodec.list JsonCodec.string)).decode args
  let extra ← (propAliasDefaultTry "extra" [] [] (JsonCodec.list JsonCodec.string)).decode args
  return .ailib (.cargoBuild rel pkgs extra)

private def cargoCheckDecoder : ToolArgsDecoder := fun args => do
  let pkgs ← (propAliasDefaultTry "packages" [] [] (JsonCodec.list JsonCodec.string)).decode args
  let extra ← (propAliasDefaultTry "extra" [] [] (JsonCodec.list JsonCodec.string)).decode args
  return .ailib (.cargoCheck pkgs extra)

private def cargoClippyDecoder : ToolArgsDecoder := fun args => do
  let pkgs ← (propAliasDefaultTry "packages" [] [] (JsonCodec.list JsonCodec.string)).decode args
  let extra ← (propAliasDefaultTry "extra" [] [] (JsonCodec.list JsonCodec.string)).decode args
  return .ailib (.cargoClippy pkgs extra)

private def rustfmtCheckDecoder : ToolArgsDecoder := fun args => do
  let rawPaths ← (propAliasDefaultTry "paths" [] [] (JsonCodec.list JsonCodec.string)).decode args
  return .ailib (.rustfmtCheck (rawPaths.filterMap ValidFilePath.fromString?))

private def patchelfGuiDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAliasDefaultPath "binary" ["path"] "target/release/wezterm-gui").decode args
  return .ailib (.patchelfGui vp)

private def leanBeamEnsureDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAliasDefaultPath "root" ["path"] ".").decode args
  let tout ← (propAliasDefaultTry "timeout" [] 15 JsonCodec.nat).decode args
  return .ailib (.leanBeamEnsure vp tout)

private def leanBeamStopDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAliasDefaultPath "root" ["path"] ".").decode args
  return .ailib (.leanBeamStop vp)

private def leanBeamDecoder : ToolArgsDecoder := fun args => do
  let bargs ← (propAlias "args" [] (JsonCodec.list JsonCodec.string)).decode args
  let vp ← (propAliasDefaultPath "root" ["path"] ".").decode args
  let tail ← (propAliasDefaultTry "tail" [] 40 JsonCodec.nat).decode args
  let chk ← (propAliasDefaultTry "check" [] false JsonCodec.boolean).decode args
  return .ailib (.leanBeam bargs vp tail chk)

private def leanLspDecoder : ToolArgsDecoder := fun args => do
  let vp ← (propAliasDefaultPath "root" ["path"] ".").decode args
  let toolOpt ← (propOptionalFirst ["tool"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let argsJson ← (propOptionalFirst ["arguments"] compressedJsonStringCodec).decode args
  let tout ← (propAliasDefaultTry "timeout" [] 60 JsonCodec.nat).decode args
  return .ailib (.leanLsp toolOpt argsJson vp tout)

private def groqChatDecoder : ToolArgsDecoder := fun args => do
  let pr ← (propAlias "prompt" ["message", "text"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let modelOpt ← (propOptionalFirst ["model"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let maxTok ← (propAliasDefaultTry "max_tokens" [] 4096 JsonCodec.nat).decode args
  return .ailib (.groqChat pr modelOpt maxTok)

private def groqAgentDecoder : ToolArgsDecoder := fun args => do
  let tk ← (propAlias "task" ["prompt"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let modelOpt ← (propOptionalFirst ["model"] NonEmptyExtra.nonEmptyStringCodec).decode args
  let cwdOpt ← (propOptionalFirst ["cwd"] validPathArgCodec).decode args
  let steps ← (propAliasDefaultTry "max_steps" [] 20 JsonCodec.nat).decode args
  let ctout ← (propAliasDefaultTry "command_timeout" [] 300 JsonCodec.nat).decode args
  return .ailib (.groqAgent tk modelOpt cwdOpt steps ctout)

-- ============================================================
-- Registry
-- ============================================================

private def registerAliases (m : Std.HashMap String ToolArgsDecoder)
    (names : List String) (dec : ToolArgsDecoder) : Std.HashMap String ToolArgsDecoder :=
  names.foldl (fun acc k => acc.insert k dec) m

private def toolRegistry : Std.HashMap String ToolArgsDecoder := Id.run do
  let mut m : Std.HashMap String ToolArgsDecoder := {}
  let bashDec := execToolDecoder .bash "command" ["code", "script"]
  let pyDec := execToolDecoder .python "code" ["script", "command"]
  let nodeDec := execToolDecoder .node "code" ["script", "command"]
  let bunDec := execToolDecoder .bun "code" ["script", "command"]
  m := registerAliases m [
    "bash", "shell", "execute", "exec", "run_command",
    "shell_command", "run_shell_command", "execute_command", "local_shell",
    "terminal", "sh", "zsh", "run_bash"
  ] bashDec
  m := registerAliases m ["python", "py", "python3", "run_python", "ailib"] pyDec
  m := registerAliases m ["node", "nodejs"] nodeDec
  m := registerAliases m ["bun"] bunDec
  m := registerAliases m [
    "write_file", "write", "create_file", "createfile", "save_file",
    "write_to_file", "overwrite_file", "put_file", "file_write"
  ] writeToolDecoder
  m := registerAliases m ["delete_file", "delete", "deletefile", "remove_file", "unlink"] deleteToolDecoder
  m := registerAliases m ["cd", "change_dir", "chdir"] cdToolDecoder
  m := registerAliases m ["read_file", "read", "view_file", "cat", "show_lines"] readToolDecoder
  m := m.insert "show_match" showMatchDecoder
  m := m.insert "find_lines" findLinesDecoder
  m := m.insert "find_line" findLineDecoder
  m := m.insert "replace_lines" replaceLinesDecoder
  m := m.insert "remove_lines" removeLinesDecoder
  m := m.insert "rm" rmDecoder
  m := m.insert "replace_between" replaceBetweenDecoder
  m := registerAliases m ["edit_file", "str_replace", "replace", "replace_in_file", "replace_text"] editToolDecoder
  m := m.insert "ensure_text" ensureTextDecoder
  m := m.insert "replace_regex" replaceRegexDecoder
  m := m.insert "insert_before" insertBeforeDecoder
  m := m.insert "insert_after" insertAfterDecoder
  m := m.insert "write_new_file" writeNewFileDecoder
  m := m.insert "run" runDecoder
  m := m.insert "git" gitDecoder
  m := m.insert "git_branch" (fun _ => .ok (.ailib .gitBranch))
  m := m.insert "git_rev" gitRevDecoder
  m := m.insert "git_is_clean" (fun _ => .ok (.ailib .gitIsClean))
  m := m.insert "git_is_ancestor" gitIsAncestorDecoder
  m := registerAliases m ["grep", "grep_search", "search_files", "rg"] grepDecoder
  m := registerAliases m ["glob", "find_files", "fd"] globDecoder
  m := registerAliases m ["list_dir", "list_directory", "ls", "dir"] listDirDecoder
  m := m.insert "pwd" (fun _ => .ok (.ailib (.run (nesStr "pwd") 30 30 false true false)))
  m := m.insert "gh" ghDecoder
  m := m.insert "cargo_test" cargoTestDecoder
  m := m.insert "cargo_build" cargoBuildDecoder
  m := m.insert "cargo_check" cargoCheckDecoder
  m := m.insert "cargo_clippy" cargoClippyDecoder
  m := m.insert "rustfmt_check" rustfmtCheckDecoder
  m := m.insert "patchelf_gui" patchelfGuiDecoder
  m := m.insert "lean_beam_ensure" leanBeamEnsureDecoder
  m := m.insert "lean_beam_stop" leanBeamStopDecoder
  m := m.insert "lean_beam" leanBeamDecoder
  m := m.insert "lean_lsp" leanLspDecoder
  m := m.insert "groq_chat" groqChatDecoder
  m := m.insert "groq_agent" groqAgentDecoder
  return m

def toolCallToEntry (call : ExtractedToolCall) : Except UnsupportedToolCommand ToolCommand :=
  let rawName := call.name.trimAscii
  let base := call.basePath
  match NonEmptyStringSlice.fromSlice? rawName with
  | none =>
    .error { path := base, name := rawName, reason := .missingArgument (nesSlice "name") }
  | some nameNes =>
    match JsonCodec.jobject.decode call.args with
    | .error err =>
      .error (decodeErrToUnsupported base rawName err)
    | .ok argsObj =>
      match toolRegistry.get? rawName.copy.toLower with
      | none =>
        .error { path := base, name := rawName, reason := .unknownTool nameNes }
      | some decoder =>
        match decoder argsObj with
        | .ok cmd => .ok cmd
        | .error err => .error (decodeErrToUnsupported base rawName err)

def toolCallsToEntries (calls : List ExtractedToolCall) :
    Option (NonEmptyList (Except UnsupportedToolCommand ToolCommand)) :=
  match calls.map toolCallToEntry with
  | [] => none
  | x :: xs => some ⟨x, xs⟩

end AiResponseParser
