import Lean.Data.Json
import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic
import LeanServerParserModel.Types
import LeanServerParserModel.TypesToString
import LeanServerParserModel.LexerTypes
import LeanServerParserModel.StringUtils
import LeanServerParserModel.JsonToolProviders

namespace LeanServerParserModel

open Lean
open NonEmpty.String
open NonEmpty.ListCorrectByConstruction

private def nes (s : String) (h : s ≠ "" := by decide) : NonEmptyString := ⟨s, h⟩

private def argPath (base : JsonPath) (argName : NonEmptyString) : JsonPath :=
  base ++ [.key (nes "arguments"), .key argName]

private def argsPath (base : JsonPath) : JsonPath :=
  base ++ [.key (nes "arguments")]

private def mkErr (path : JsonPath) (rawName : String) (reason : UnsupportedToolReason) :
    Sum ToolCommand UnsupportedToolCommand :=
  .inr {
    path := path
    name := NonEmptyString.fromString? (trimStr rawName)
    reason := reason
  }

private def pickNonEmptyStrKey (args : Json) (keys : List String) : Option (String × NonEmptyString) :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.str s) =>
      (NonEmptyString.fromString? s).map fun v => (k, v)
    | _ => none

private def pickAnyStrKey (args : Json) (keys : List String) : Option (String × String) :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.str s) => some (k, s)
    | _ => none

private def pickNat (args : Json) (keys : List String) : Option Nat :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.num n) =>
      if n.exponent == 0 && n.mantissa >= 0 then some n.mantissa.toNat else none
    | _ => none

private def pickBool (args : Json) (keys : List String) : Option Bool :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.bool b) => some b
    | _ => none

private def pickStringList (args : Json) (keys : List String) : Option (List String) :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.arr arr) =>
      let strs := arr.toList.filterMap fun
        | .str s => some s
        | _ => none
      if strs.length == arr.size then some strs else none
    | _ => none

private def pickValidPath (base : JsonPath) (rawName : String) (args : Json) (keys : List String) (reqKey : NonEmptyString) :
    Except UnsupportedToolCommand ValidFilePath :=
  match pickAnyStrKey args keys with
  | none =>
    .error { path := argsPath base, name := NonEmptyString.fromString? (trimStr rawName), reason := .missingArgument reqKey }
  | some (usedKey, raw) =>
    match ValidFilePath.fromString? raw with
    | some vp => .ok vp
    | none =>
      let kNes := (NonEmptyString.fromString? usedKey).getD reqKey
      .error { path := argPath base kNes, name := NonEmptyString.fromString? (trimStr rawName), reason := .invalidFilePath raw }

private def pickOptionalValidPath (base : JsonPath) (rawName : String) (args : Json) (keys : List String) (defaultStr : String) :
    Except UnsupportedToolCommand ValidFilePath :=
  match pickAnyStrKey args keys with
  | none =>
    match ValidFilePath.fromString? defaultStr with
    | some vp => .ok vp
    | none => .error { path := argsPath base, name := NonEmptyString.fromString? (trimStr rawName), reason := .invalidFilePath defaultStr }
  | some (usedKey, raw) =>
    match ValidFilePath.fromString? raw with
    | some vp => .ok vp
    | none =>
      let kNes := (NonEmptyString.fromString? usedKey).getD (nes "path")
      .error { path := argPath base kNes, name := NonEmptyString.fromString? (trimStr rawName), reason := .invalidFilePath raw }

private def pathKeys : List String := ["path", "file_path", "filepath", "file", "target_file"]
private def writeContentKeys : List String := ["content", "text", "data", "contents"]
private def cdPathKeys : List String := ["path", "dir", "directory", "target"]
private def listPathKeys : List String := ["path", "dir_path", "directory", "dir", "target", "target_directory"]
private def editOldKeys : List String := ["old_string", "old_str", "old_text", "old", "search", "target_content", "TargetContent"]
private def editNewKeys : List String := ["new_string", "new_str", "new_text", "new", "replace", "replacement_content", "ReplacementContent"]
private def patternKeys : List String := ["pattern", "query", "regex", "glob", "text"]

private structure LangToolSpec where
  lang : ExecLang
  argKeys : List String

private def lookupLangTool (name : String) : Option LangToolSpec :=
  let bashKeys := ["command", "code", "script"]
  let pyKeys := ["code", "script", "command"]
  match name with
  | "bash" | "shell" | "execute" | "exec" | "run_command"
  | "shell_command" | "run_shell_command" | "execute_command" | "local_shell"
  | "terminal" | "sh" | "zsh" | "run_bash" =>
    some { lang := .bash, argKeys := bashKeys }
  | "python" | "py" | "python3" | "run_python" | "ailib" =>
    some { lang := .python, argKeys := pyKeys }
  | "node" | "nodejs" =>
    some { lang := .node, argKeys := pyKeys }
  | "bun" =>
    some { lang := .bun, argKeys := pyKeys }
  | _ => none

private def writeTools : List String := [
  "write_file", "write", "create_file", "createfile", "save_file",
  "write_to_file", "overwrite_file", "put_file", "file_write"
]
private def deleteTools : List String := [
  "delete_file", "delete", "deletefile", "remove_file", "unlink"
]
private def cdTools : List String := ["cd", "change_dir", "chdir"]
private def readTools : List String := ["read_file", "read", "view_file", "cat", "show_lines"]
private def editTools : List String := ["edit_file", "str_replace", "replace", "replace_in_file", "replace_text"]
private def listTools : List String := ["list_dir", "list_directory", "ls", "dir"]
private def grepTools : List String := ["grep", "grep_search", "search_files", "rg"]
private def globTools : List String := ["glob", "find_files", "fd"]
private def pwdTools : List String := ["pwd"]

def toolCallToEntry (call : ExtractedToolCall) : Sum ToolCommand UnsupportedToolCommand :=
  let rawName := trimStr call.name
  let name := toLowerAscii rawName
  let base := call.basePath
  match NonEmptyString.fromString? rawName with
  | none =>
    mkErr base call.name (.missingArgument (nes "name"))
  | some nameNes =>
    match (some call.args : Option Json) with
    | none => mkErr (argsPath base) rawName .malformedArguments
    | some args =>
      if !isJsonObj args then
        mkErr (argsPath base) rawName .malformedArguments
      else
        -- 1. Core exec tools
        match lookupLangTool name with
        | some spec =>
          let reqKey := match spec.lang with | .bash => nes "command" | _ => nes "code"
          match pickAnyStrKey args spec.argKeys with
          | none => mkErr (argsPath base) rawName (.missingArgument reqKey)
          | some (usedKey, rawCode) =>
            match NonEmptyString.fromString? rawCode with
            | none =>
              let kNes := (NonEmptyString.fromString? usedKey).getD reqKey
              mkErr (argPath base kNes) rawName .emptyCode
            | some codeNes =>
              let timeoutRes : Except UnsupportedToolCommand ValidMinutesDuration :=
                match pickAnyStrKey args ["timeout"] with
                | none => .ok ValidMinutesDuration.default1h
                | some (_, rawT) =>
                  match ValidMinutesDuration.parse? rawT with
                  | some vd => .ok vd
                  | none => .error {
                      path := argPath base (nes "timeout")
                      name := some nameNes
                      reason := .invalidArgument (nes "timeout") (nes "duration between 1m and 1440m")
                    }
              match timeoutRes with
              | .ok timeout => .inl (.core (.execute spec.lang codeNes timeout))
              | .error err => .inr err
        | none =>
          -- 2. Core write
          if writeTools.contains name then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickAnyStrKey args writeContentKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "content"))
              | some (_, rawContent) =>
                match NonEmptyString.fromString? rawContent with
                | none => mkErr (argPath base (nes "content")) rawName .emptyCode
                | some contentNes =>
                  let lang := match pickAnyStrKey args ["language", "lang"] with
                    | some (_, l) => MaybeExecLang.ofString l
                    | none => .inr "text"
                  .inl (.core (.write vp contentNes lang))
          -- 3. Core delete
          else if deleteTools.contains name then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp => .inl (.core (.delete vp))
          -- 4. Core cd
          else if cdTools.contains name then
            match pickValidPath base rawName args cdPathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp => .inl (.core (.cd vp))
          -- 5. Native ailib + agentic aliases
          else if readTools.contains name then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              let fromL := (pickNat args ["from_line", "offset", "start_line"]).getD 1
              let toL :=
                match pickNat args ["to_line", "end_line"] with
                | some e => e
                | none =>
                  match pickNat args ["limit"] with
                  | some lim => fromL + lim - 1
                  | none => 0
              let numbered := (pickBool args ["numbered"]).getD false
              .inl (.ailib (.showLines vp fromL toL numbered))
          else if name == "show_match" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args patternKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | some (_, pat) =>
                let bef := (pickNat args ["before"]).getD 2
                let aft := (pickNat args ["after"]).getD 10
                let rx := (pickBool args ["regex"]).getD false
                let num := (pickBool args ["numbered"]).getD false
                .inl (.ailib (.showMatch vp pat bef aft rx num))
          else if name == "find_lines" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args patternKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | some (_, pat) =>
                let rx := (pickBool args ["regex"]).getD false
                .inl (.ailib (.findLines vp pat rx))
          else if name == "find_line" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args patternKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | some (_, pat) =>
                let rx := (pickBool args ["regex"]).getD false
                let uniq := (pickBool args ["unique"]).getD true
                .inl (.ailib (.findLine vp pat rx uniq))
          else if name == "replace_lines" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNat args ["from_line"], pickNat args ["to_line"], pickAnyStrKey args ["new_text", "new", "content"] with
              | some fl, some tl, some (_, nt) =>
                let es := (pickAnyStrKey args ["expect_start"]).map (·.2)
                let ee := (pickAnyStrKey args ["expect_end"]).map (·.2)
                .inl (.ailib (.replaceLines vp fl tl nt es ee))
              | none, _, _ => mkErr (argsPath base) rawName (.missingArgument (nes "from_line"))
              | _, none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "to_line"))
              | _, _, none => mkErr (argsPath base) rawName (.missingArgument (nes "new_text"))
          else if name == "remove_lines" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNat args ["from_line"], pickNat args ["to_line"] with
              | some fl, some tl =>
                let es := (pickAnyStrKey args ["expect_start"]).map (·.2)
                let ee := (pickAnyStrKey args ["expect_end"]).map (·.2)
                .inl (.ailib (.removeLines vp fl tl es ee))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "from_line"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "to_line"))
          else if name == "rm" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp => .inl (.ailib (.rm vp))
          else if name == "replace_between" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args ["start_anchor"], pickNonEmptyStrKey args ["end_anchor"], pickAnyStrKey args ["new_text", "new", "content"] with
              | some (_, sa), some (_, ea), some (_, nt) =>
                let incl := (pickBool args ["inclusive"]).getD true
                .inl (.ailib (.replaceBetween vp sa ea nt incl))
              | none, _, _ => mkErr (argsPath base) rawName (.missingArgument (nes "start_anchor"))
              | _, none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "end_anchor"))
              | _, _, none => mkErr (argsPath base) rawName (.missingArgument (nes "new_text"))
          else if editTools.contains name then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args editOldKeys, pickAnyStrKey args editNewKeys with
              | some (_, oldNes), some (_, newTxt) =>
                let cnt := match pickNat args ["count"] with
                  | some c => c
                  | none => if (pickBool args ["replace_all", "replaceAll"]).getD false then 0 else 1
                .inl (.ailib (.replaceText vp oldNes newTxt cnt))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "old"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "new"))
          else if name == "ensure_text" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args editOldKeys, pickAnyStrKey args editNewKeys with
              | some (_, oldNes), some (_, newTxt) =>
                let cnt := (pickNat args ["count"]).getD 1
                .inl (.ailib (.ensureText vp oldNes newTxt cnt))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "old"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "new"))
          else if name == "replace_regex" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args patternKeys, pickAnyStrKey args ["repl", "new", "new_text"] with
              | some (_, patNes), some (_, repl) =>
                let cnt := (pickNat args ["count"]).getD 1
                .inl (.ailib (.replaceRegex vp patNes repl cnt))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "repl"))
          else if name == "insert_before" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args ["anchor"], pickNonEmptyStrKey args ["text", "content"] with
              | some (_, anc), some (_, txt) => .inl (.ailib (.insertBefore vp anc txt))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "anchor"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "text"))
          else if name == "insert_after" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickNonEmptyStrKey args ["anchor"], pickNonEmptyStrKey args ["text", "content"] with
              | some (_, anc), some (_, txt) => .inl (.ailib (.insertAfter vp anc txt))
              | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "anchor"))
              | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "text"))
          else if name == "write_new_file" then
            match pickValidPath base rawName args pathKeys (nes "path") with
            | .error err => .inr err
            | .ok vp =>
              match pickAnyStrKey args writeContentKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "content"))
              | some (_, content) =>
                let skip := (pickBool args ["skip_if_exists"]).getD false
                .inl (.ailib (.writeNewFile vp content skip))
          else if name == "run" then
            match pickNonEmptyStrKey args ["cmd", "command"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "cmd"))
            | some (_, cmdNes) =>
              let tout := (pickNat args ["timeout"]).getD 300
              let tail := (pickNat args ["tail"]).getD 30
              let chk := (pickBool args ["check"]).getD false
              let strip := (pickBool args ["strip_ansi"]).getD true
              let quiet := (pickBool args ["quiet"]).getD false
              .inl (.ailib (.run cmdNes tout tail chk strip quiet))
          else if name == "git" then
            match pickStringList args ["args"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "args"))
            | some gargs =>
              let tail := (pickNat args ["tail"]).getD 30
              let chk := (pickBool args ["check"]).getD false
              let rtk := pickBool args ["rtk"]
              let quiet := (pickBool args ["quiet"]).getD false
              .inl (.ailib (.git gargs tail chk rtk quiet))
          else if name == "git_branch" then .inl (.ailib .gitBranch)
          else if name == "git_rev" then
            let ref := match pickNonEmptyStrKey args ["ref"] with | some (_, r) => r | none => nes "HEAD"
            .inl (.ailib (.gitRev ref))
          else if name == "git_is_clean" then .inl (.ailib .gitIsClean)
          else if name == "git_is_ancestor" then
            match pickNonEmptyStrKey args ["ancestor"], pickNonEmptyStrKey args ["descendant"] with
            | some (_, a), some (_, d) => .inl (.ailib (.gitIsAncestor a d))
            | none, _ => mkErr (argsPath base) rawName (.missingArgument (nes "ancestor"))
            | _, none => mkErr (argsPath base) rawName (.missingArgument (nes "descendant"))
          else if grepTools.contains name then
            let tail := (pickNat args ["tail"]).getD 30
            let chk := (pickBool args ["check"]).getD false
            match pickStringList args ["args"] with
            | some rargs => .inl (.ailib (.rg rargs tail chk))
            | none =>
              match pickNonEmptyStrKey args patternKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | some (_, pat) =>
                let target := match pickAnyStrKey args listPathKeys with | some (_, p) => p | none => "."
                .inl (.ailib (.rg [pat.toString, target] tail chk))
          else if globTools.contains name then
            let tail := (pickNat args ["tail"]).getD 30
            let chk := (pickBool args ["check"]).getD false
            match pickStringList args ["args"] with
            | some fargs => .inl (.ailib (.fd fargs tail chk))
            | none =>
              match pickNonEmptyStrKey args patternKeys with
              | none => mkErr (argsPath base) rawName (.missingArgument (nes "pattern"))
              | some (_, pat) =>
                let target := match pickAnyStrKey args listPathKeys with | some (_, p) => p | none => "."
                .inl (.ailib (.fd ["--glob", pat.toString, target] tail chk))
          else if listTools.contains name then
            let target := match pickAnyStrKey args listPathKeys with | some (_, p) => p | none => "."
            .inl (.ailib (.fd ["--max-depth", "1", ".", target] 200 false))
          else if pwdTools.contains name then
            .inl (.ailib (.run (nes "pwd") 30 30 false true false))
          else if name == "gh" then
            match pickStringList args ["args"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "args"))
            | some gargs =>
              let tail := (pickNat args ["tail"]).getD 30
              let chk := (pickBool args ["check"]).getD false
              let rtk := pickBool args ["rtk"]
              let jo := (pickBool args ["json_out"]).getD false
              .inl (.ailib (.gh gargs tail chk rtk jo))
          else if name == "cargo_test" then
            .inl (.ailib (.cargoTest ((pickStringList args ["packages"]).getD []) ((pickStringList args ["extra"]).getD [])))
          else if name == "cargo_build" then
            let rel := (pickBool args ["release"]).getD true
            .inl (.ailib (.cargoBuild rel ((pickStringList args ["packages"]).getD []) ((pickStringList args ["extra"]).getD [])))
          else if name == "cargo_check" then
            .inl (.ailib (.cargoCheck ((pickStringList args ["packages"]).getD []) ((pickStringList args ["extra"]).getD [])))
          else if name == "cargo_clippy" then
            .inl (.ailib (.cargoClippy ((pickStringList args ["packages"]).getD []) ((pickStringList args ["extra"]).getD [])))
          else if name == "rustfmt_check" then
            let paths := ((pickStringList args ["paths"]).getD []).filterMap ValidFilePath.fromString?
            .inl (.ailib (.rustfmtCheck paths))
          else if name == "patchelf_gui" then
            match pickOptionalValidPath base rawName args ["binary", "path"] "target/release/wezterm-gui" with
            | .error err => .inr err
            | .ok vp => .inl (.ailib (.patchelfGui vp))
          else if name == "lean_beam_ensure" then
            match pickOptionalValidPath base rawName args ["root", "path"] "." with
            | .error err => .inr err
            | .ok vp => .inl (.ailib (.leanBeamEnsure vp ((pickNat args ["timeout"]).getD 15)))
          else if name == "lean_beam_stop" then
            match pickOptionalValidPath base rawName args ["root", "path"] "." with
            | .error err => .inr err
            | .ok vp => .inl (.ailib (.leanBeamStop vp))
          else if name == "lean_beam" then
            match pickStringList args ["args"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "args"))
            | some bargs =>
              match pickOptionalValidPath base rawName args ["root", "path"] "." with
              | .error err => .inr err
              | .ok vp =>
                .inl (.ailib (.leanBeam bargs vp ((pickNat args ["tail"]).getD 40) ((pickBool args ["check"]).getD false)))
          else if name == "lean_lsp" then
            match pickOptionalValidPath base rawName args ["root", "path"] "." with
            | .error err => .inr err
            | .ok vp =>
              let toolOpt := (pickNonEmptyStrKey args ["tool"]).map (·.2)
              let argsJson := match getField? args "arguments" with
                | some j => some j.compress
                | none => none
              .inl (.ailib (.leanLsp toolOpt argsJson vp ((pickNat args ["timeout"]).getD 60)))
          else if name == "groq_chat" then
            match pickNonEmptyStrKey args ["prompt", "message", "text"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "prompt"))
            | some (_, pr) =>
              let modelOpt := (pickNonEmptyStrKey args ["model"]).map (·.2)
              .inl (.ailib (.groqChat pr modelOpt ((pickNat args ["max_tokens"]).getD 4096)))
          else if name == "groq_agent" then
            match pickNonEmptyStrKey args ["task", "prompt"] with
            | none => mkErr (argsPath base) rawName (.missingArgument (nes "task"))
            | some (_, tk) =>
              let modelOpt := (pickNonEmptyStrKey args ["model"]).map (·.2)
              let cwdOpt := (pickAnyStrKey args ["cwd"]).bind (fun (_, p) => ValidFilePath.fromString? p)
              .inl (.ailib (.groqAgent tk modelOpt cwdOpt ((pickNat args ["max_steps"]).getD 20) ((pickNat args ["command_timeout"]).getD 300)))
          else
            mkErr base rawName (.unknownTool nameNes)

def toolCallsToEntries (calls : List ExtractedToolCall) :
    Option (NonEmptyList (Sum ToolCommand UnsupportedToolCommand)) :=
  match calls.map toolCallToEntry with
  | [] => none
  | x :: xs => some ⟨x, xs⟩

end LeanServerParserModel
