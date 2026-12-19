module

public import AiResponseParser.Types.FromString
public import AiResponseParser.Types.ToString
public import LenientJsonParser.Core
public import NonEmptyExtra.JsonCodec

@[expose] public section

namespace AiResponseParser.ToolsCodec

open Lean
open NonEmpty.String
open NonEmpty.StringSlice
open KnownCodeLanguages
open JsonCodec
open NonEmptyExtra
open LenientJsonParser

def nesStr (s : String) (h : s ≠ "" := by decide) : NonEmptyString :=
  ⟨s, h⟩

-- ============================================================
-- Schema AST (Google AI Function Declaration compatible)
-- ============================================================

inductive ToolParamType where
  | string (enumValues : Option (List String) := none)
  | integer
  | boolean
  | array (items : ToolParamType)
  | object
  deriving Repr, BEq

partial def ToolParamType.toJsonPairs : ToolParamType → List (String × Json)
  | .string none => [("type", Json.str "STRING")]
  | .string (some vals) =>
    [("type", Json.str "STRING"), ("enum", Json.arr (vals.toArray.map Json.str))]
  | .integer => [("type", Json.str "INTEGER")]
  | .boolean => [("type", Json.str "BOOLEAN")]
  | .array items =>
    [("type", Json.str "ARRAY"), ("items", Json.mkObj items.toJsonPairs)]
  | .object => [("type", Json.str "OBJECT")]

structure ToolParamField where
  name : String
  type : ToolParamType
  description : String
  required : Bool
  deriving Repr, BEq

def ToolParamField.toPropertyPair (f : ToolParamField) : String × Json :=
  (f.name, Json.mkObj (f.type.toJsonPairs ++ [("description", Json.str f.description)]))

-- ============================================================
-- Descriptions metadata (single source of truth)
-- ============================================================

def timeoutDescription : String := "Execution timeout in whole minutes (integer), or a duration string such as '5m' or '1h'. Minimum is 1m; maximum is 24h."
def tailDescription : String := "Maximum number of output lines to return."
def checkDescription : String := "Whether to treat a non-zero exit code as an error."
def argsDescription : String := "List of command-line arguments."
def pathDescription : String := "File or directory path."
def contentDescription : String := "Complete content to write to the file."
def fromLineDescription : String := "1-indexed first line."
def toLineDescription : String := "Last line, inclusive."
def numberedDescription : String := "Whether to include line numbers."
def patternDescription : String := "Search pattern, regular expression, or glob."
def regexDescription : String := "Whether the pattern should be interpreted as a regular expression."
def newTextDescription : String := "Replacement text."
def expectStartDescription : String := "Optional expected beginning of the original text."
def expectEndDescription : String := "Optional expected ending of the original text."
def oldStringDescription : String := "Existing text to find."
def countDescription : String := "Maximum number of replacements. Zero means replace all."
def anchorDescription : String := "Text used to locate the insertion point."
def textDescription : String := "Text to insert."
def quietDescription : String := "Suppress unnecessary command output."
def rtkDescription : String := "Whether to use rtk."
def packagesDescription : String := "Cargo package selection."
def extraDescription : String := "Additional arguments passed to Cargo."
def rootDescription : String := "Project root directory. Defaults to the current directory."
def modelDescription : String := "Model identifier."
def codeDescription : String := "Code to execute."

-- ============================================================
-- Domain argument codecs (JsonCodec + ToolParamType)
-- ============================================================

structure ToolArgCodec (α : Type) where
  codec : JsonCodec.JsonCodec α
  schema : ToolParamType

namespace ToolArgCodec

def codeSlice : ToolArgCodec NonEmptyStringSlice where
  schema := .string
  codec := Codec.codec'
    (fun j => match j with
      | .str s =>
        match NonEmptyStringSlice.fromString? s with
        | some v => .ok v
        | none => .error (.named "EmptyCode" (.unexpectedValue j))
      | _ => .error (.typeMismatch "String"))
    (fun v => .str v.toString)

def validPath : ToolArgCodec ValidFilePath where
  schema := .string
  codec := Codec.codec'
    (fun j => match j with
      | .str s =>
        match ValidFilePath.fromString? s with
        | some vp => .ok vp
        | none => .error (.named "InvalidFilePath" (.unexpectedValue (.str s)))
      | _ => .error (.typeMismatch "String"))
    (fun vp => .str vp.toString)

def timeoutDuration : ToolArgCodec ValidMinutesDuration where
  schema := .integer
  codec := Codec.codec'
    (fun j => match j with
      | .str s =>
        match ValidMinutesDuration.parse? s with
        | some vd => .ok vd
        | none => .error (.named "InvalidTimeout" (.unexpectedValue j))
      | .num n =>
        if n.exponent == 0 && n.mantissa > 0 then
          match ValidMinutesDuration.ofMinutes? n.mantissa.toNat with
          | some vd => .ok vd
          | none => .error (.named "InvalidTimeout" (.unexpectedValue j))
        else .error (.named "InvalidTimeout" (.unexpectedValue j))
      | _ => .error (.typeMismatch "String or Number"))
    (fun vd => .num ⟨Int.ofNat vd.minutes, 0⟩)

def maybeLang : ToolArgCodec MaybeLang where
  schema := .string
  codec := Codec.dimap
    (fun ml => ml.toSlice.copy)
    (fun s => MaybeLang.ofSlice s.trimAscii.copy.toLower.toSlice)
    JsonCodec.string

def jsonObjectString : ToolArgCodec String where
  schema := .object
  codec := Codec.codec'
    (fun j => .ok j.compress)
    (fun s => (parseJsonSafe s).getD (.str s))

def string : ToolArgCodec String :=
  { codec := JsonCodec.string, schema := .string }

def nonEmptyString : ToolArgCodec NonEmptyString :=
  { codec := NonEmptyExtra.nonEmptyStringCodec, schema := .string }

def nat : ToolArgCodec Nat :=
  { codec := JsonCodec.nat, schema := .integer }

def bool : ToolArgCodec Bool :=
  { codec := JsonCodec.boolean, schema := .boolean }

def list {α : Type} (c : ToolArgCodec α) : ToolArgCodec (List α) :=
  { codec := JsonCodec.list c.codec, schema := .array c.schema }

end ToolArgCodec

-- ============================================================
-- Composable Applicative ToolParamsCodec
-- ============================================================

structure ToolParamsCodec (α : Type) where
  decode : ValidMinutesDuration → Json → Except JsonDecodeError α
  fields : List ToolParamField

namespace ToolParamsCodec

instance : Functor ToolParamsCodec where
  map f c := { decode := fun timeout j => f <$> c.decode timeout j, fields := c.fields }

instance : Applicative ToolParamsCodec where
  pure x := { decode := fun _ _ => .ok x, fields := [] }
  seq cf cx :=
    let c2 := cx ()
    { decode := fun timeout j => cf.decode timeout j <*> c2.decode timeout j
      fields := cf.fields ++ c2.fields }

def req {α : Type} (name : String) (aliases : List String := [])
    (c : ToolArgCodec α) (desc : String) : ToolParamsCodec α where
  decode := fun _ => (propAlias name aliases c.codec).decode
  fields := [{ name, type := c.schema, description := desc, required := true }]

def opt {α : Type} (name : String) (aliases : List String := [])
    (c : ToolArgCodec α) (desc : String) : ToolParamsCodec (Option α) where
  decode := fun _ => (propOptionalFirst (name :: aliases) c.codec).decode
  fields := [{ name, type := c.schema, description := desc, required := false }]

def defaulted {α : Type} (name : String) (aliases : List String := [])
    (defaultVal : α) (c : ToolArgCodec α) (desc : String) : ToolParamsCodec α where
  decode := fun _ => (propAliasDefaultTry name aliases defaultVal c.codec).decode
  fields := [{ name, type := c.schema, description := desc, required := false }]

def defaultedStrict {α : Type} (name : String) (aliases : List String := [])
    (defaultVal : α) (c : ToolArgCodec α) (desc : String) : ToolParamsCodec α where
  decode := fun _ => (propAliasDefault name aliases defaultVal c.codec).decode
  fields := [{ name, type := c.schema, description := desc, required := false }]

def defaultedPath (name : String) (aliases : List String := [])
    (defaultStr : String) (desc : String) : ToolParamsCodec ValidFilePath where
  decode _ j := do
    match ← (propAliasOptional name aliases ToolArgCodec.validPath.codec).decode j with
    | some vp => return vp
    | none =>
      match ValidFilePath.fromString? defaultStr with
      | some vp => return vp
      | none => .error (.atKey name (.named "InvalidFilePath" (.unexpectedValue (.str defaultStr))))
  fields := [{ name, type := .string, description := desc, required := false }]

/-- Use `primary` for both schema generation and primary decoding, falling back to `fallback` at decode time. -/
def withFallback {α : Type} (primary : ToolParamsCodec α)
    (fallback : ValidMinutesDuration → Json → Except JsonDecodeError α) : ToolParamsCodec α where
  decode timeout j :=
    match primary.decode timeout j with
    | .ok v => .ok v
    | .error _ => fallback timeout j
  fields := primary.fields

def mapWithContext {α β : Type} (f : ValidMinutesDuration → α → β)
    (codec : ToolParamsCodec α) : ToolParamsCodec β where
  decode timeout j := f timeout <$> codec.decode timeout j
  fields := codec.fields

end ToolParamsCodec

-- ============================================================
-- Tool specification & JSON declaration rendering
-- ============================================================

structure ToolSpec where
  name : String
  aliases : List String := []
  description : String
  params : ToolParamsCodec ToolCommand

def ToolSpec.toGoogleJson (spec : ToolSpec) : Json :=
  let properties := spec.params.fields.map ToolParamField.toPropertyPair
  let required := spec.params.fields.filter (·.required) |>.toArray |>.map (fun f => Json.str f.name)
  Json.mkObj [
    ("name", Json.str spec.name),
    ("description", Json.str spec.description),
    ("parameters", Json.mkObj [
      ("type", Json.str "OBJECT"),
      ("properties", Json.mkObj properties),
      ("required", Json.arr required)
    ])
  ]

-- ============================================================
-- Shared alias key lists
-- ============================================================

def pathKeys : List String := ["file_path", "filepath", "file", "target_file"]
def writeContentKeys : List String := ["text", "data", "contents"]
def cdPathKeys : List String := ["dir", "directory", "target"]
def listPathKeys : List String := ["dir_path", "directory", "dir", "target", "target_directory"]
def editOldKeys : List String := ["old_string", "old_str", "old_text", "search", "target_content", "TargetContent"]
def editNewKeys : List String := ["new_string", "new_str", "new_text", "replace", "replacement_content", "ReplacementContent"]
def patternKeys : List String := ["query", "regex", "glob", "text"]

open ToolParamsCodec in
def execParams (lang : ExecutableByServerCodeLang)
    (reqKey : String) (aliases : List String) (reqDesc : String) : ToolParamsCodec ToolCommand :=
  mapWithContext (fun defaultTimeout (code, timeout) =>
    .core (.execute lang code (timeout.getD defaultTimeout))) <|
  (fun code timeout => (code, timeout))
    <$> req reqKey aliases ToolArgCodec.codeSlice reqDesc
    <*> opt "timeout" [] ToolArgCodec.timeoutDuration timeoutDescription

open ToolParamsCodec in
def grepPatternParams : ToolParamsCodec ToolCommand :=
  (fun pat target tail chk => .ailib (.rg [pat.toString, target] tail chk))
    <$> req "pattern" patternKeys ToolArgCodec.nonEmptyString "Regular expression pattern to search for."
    <*> defaulted "path" listPathKeys "." ToolArgCodec.string "File or directory to search (defaults to '.')."
    <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
    <*> defaulted "check" [] false ToolArgCodec.bool checkDescription

open ToolParamsCodec in
def rgArgsParams : ToolParamsCodec ToolCommand :=
  (fun rargs tail chk => .ailib (.rg rargs tail chk))
    <$> req "args" [] (ToolArgCodec.list ToolArgCodec.string) argsDescription
    <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
    <*> defaulted "check" [] false ToolArgCodec.bool checkDescription

open ToolParamsCodec in
def globPatternParams : ToolParamsCodec ToolCommand :=
  (fun pat target tail chk => .ailib (.fd ["--glob", pat.toString, target] tail chk))
    <$> req "pattern" patternKeys ToolArgCodec.nonEmptyString "Glob pattern, e.g. '**/*.ts'."
    <*> defaulted "path" listPathKeys "." ToolArgCodec.string "Root directory (defaults to '.')."
    <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
    <*> defaulted "check" [] false ToolArgCodec.bool checkDescription

open ToolParamsCodec in
def fdArgsParams : ToolParamsCodec ToolCommand :=
  (fun fargs tail chk => .ailib (.fd fargs tail chk))
    <$> req "args" [] (ToolArgCodec.list ToolArgCodec.string) argsDescription
    <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
    <*> defaulted "check" [] false ToolArgCodec.bool checkDescription

-- ============================================================
-- Canonical tool catalog (single source of truth)
-- ============================================================

open ToolParamsCodec in
def allTools : List ToolSpec := [
  -- Core execution tools
  { name := "bash"
    aliases := [
      "shell", "execute", "exec", "run_command",
      "shell_command", "run_shell_command", "execute_command", "local_shell",
      "terminal", "sh", "zsh", "run_bash"
    ]
    description := "Run a bash command in the current working directory and return stdout/stderr."
    params := execParams .bash "command" ["code", "script"] "Shell command to execute." },
  { name := "python"
    aliases := ["py", "python3", "run_python", "ailib"]
    description := "Run Python code in the current working directory. os, sys, pathlib.Path and ailib are pre-imported."
    params := execParams .python "code" ["script", "command"] codeDescription },
  { name := "node"
    aliases := ["nodejs"]
    description := "Run JavaScript code using Node.js."
    params := execParams .node "code" ["script", "command"] codeDescription },
  { name := "bun"
    description := "Run TypeScript or JavaScript code using Bun."
    params := execParams .bun "code" ["script", "command"] codeDescription },

  -- Core file / directory tools
  { name := "write_file"
    aliases := ["write", "create_file", "createfile", "save_file", "write_to_file", "overwrite_file", "put_file", "file_write"]
    description := "Create or overwrite a file."
    params :=
      (fun vp content lang => .core (.write vp content lang))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "content" writeContentKeys ToolArgCodec.codeSlice contentDescription
        <*> defaulted "language" ["lang"] (.known (.nonExecutable .text)) ToolArgCodec.maybeLang "Optional programming language identifier for the file." },
  { name := "delete_file"
    aliases := ["delete", "deletefile", "remove_file", "unlink"]
    description := "Delete a file."
    params :=
      (fun vp => .core (.delete vp))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription },
  { name := "cd"
    aliases := ["change_dir", "chdir"]
    description := "Change the persistent working directory."
    params :=
      (fun vp => .core (.cd vp))
        <$> req "path" cdPathKeys ToolArgCodec.validPath pathDescription },

  -- Native ailib file tools
  { name := "read_file"
    aliases := ["read", "view_file", "cat", "show_lines"]
    description := "Read file contents, optionally selecting a range of lines."
    params :=
      (fun vp fromL toL? limit? numbered =>
        let toL := match toL? with
          | some e => e
          | none => match limit? with | some lim => fromL + lim - 1 | none => 0
        .ailib (.showLines vp fromL toL numbered))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> defaulted "from_line" ["offset", "start_line"] 1 ToolArgCodec.nat fromLineDescription
        <*> opt "to_line" ["end_line"] ToolArgCodec.nat toLineDescription
        <*> opt "limit" [] ToolArgCodec.nat "Maximum number of lines to read."
        <*> defaulted "numbered" [] false ToolArgCodec.bool numberedDescription },
  { name := "show_match"
    description := "Find matching text in a file and display surrounding context."
    params :=
      (fun vp pat bef aft rx num => .ailib (.showMatch vp pat bef aft rx num))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "pattern" patternKeys ToolArgCodec.nonEmptyString patternDescription
        <*> defaulted "before" [] 2 ToolArgCodec.nat "Number of context lines before a match."
        <*> defaulted "after" [] 10 ToolArgCodec.nat "Number of context lines after a match."
        <*> defaulted "regex" [] false ToolArgCodec.bool regexDescription
        <*> defaulted "numbered" [] false ToolArgCodec.bool numberedDescription },
  { name := "find_lines"
    description := "Find all line numbers matching a pattern."
    params :=
      (fun vp pat rx => .ailib (.findLines vp pat rx))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "pattern" patternKeys ToolArgCodec.nonEmptyString patternDescription
        <*> defaulted "regex" [] false ToolArgCodec.bool regexDescription },
  { name := "find_line"
    description := "Find a matching line, optionally requiring a unique result."
    params :=
      (fun vp pat rx uniq => .ailib (.findLine vp pat rx uniq))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "pattern" patternKeys ToolArgCodec.nonEmptyString patternDescription
        <*> defaulted "regex" [] false ToolArgCodec.bool regexDescription
        <*> defaulted "unique" [] true ToolArgCodec.bool "Require a unique match." },
  { name := "replace_lines"
    description := "Replace a specified range of lines in a file."
    params :=
      (fun vp fl tl nt es ee => .ailib (.replaceLines vp fl tl nt es ee))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "from_line" [] ToolArgCodec.nat fromLineDescription
        <*> req "to_line" [] ToolArgCodec.nat toLineDescription
        <*> req "new_text" ["new", "content"] ToolArgCodec.string newTextDescription
        <*> opt "expect_start" [] ToolArgCodec.string expectStartDescription
        <*> opt "expect_end" [] ToolArgCodec.string expectEndDescription },
  { name := "remove_lines"
    description := "Remove a specified range of lines from a file."
    params :=
      (fun vp fl tl es ee => .ailib (.removeLines vp fl tl es ee))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "from_line" [] ToolArgCodec.nat fromLineDescription
        <*> req "to_line" [] ToolArgCodec.nat toLineDescription
        <*> opt "expect_start" [] ToolArgCodec.string expectStartDescription
        <*> opt "expect_end" [] ToolArgCodec.string expectEndDescription },
  { name := "rm"
    description := "Run the rm operation."
    params :=
      (fun vp => .ailib (.rm vp))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription },
  { name := "replace_between"
    description := "Replace text between two anchors."
    params :=
      (fun vp sa ea nt incl => .ailib (.replaceBetween vp sa ea nt incl))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "start_anchor" [] ToolArgCodec.nonEmptyString "Starting anchor delimiting the replacement region."
        <*> req "end_anchor" [] ToolArgCodec.nonEmptyString "Ending anchor delimiting the replacement region."
        <*> req "new_text" ["new", "content"] ToolArgCodec.string newTextDescription
        <*> defaulted "inclusive" [] true ToolArgCodec.bool "Whether the anchors themselves are included in the replacement." },
  { name := "edit_file"
    aliases := ["str_replace", "replace", "replace_in_file", "replace_text"]
    description := "Replace matching text in an existing file."
    params :=
      (fun vp oldNes newTxt cnt? repAll =>
        let cnt := cnt?.getD (if repAll then 0 else 1)
        .ailib (.replaceText vp oldNes newTxt cnt))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "old_string" (["old"] ++ editOldKeys.filter (· != "old_string")) ToolArgCodec.nonEmptyString oldStringDescription
        <*> req "new_string" (["new"] ++ editNewKeys.filter (· != "new_string")) ToolArgCodec.string newTextDescription
        <*> opt "count" [] ToolArgCodec.nat countDescription
        <*> defaulted "replace_all" ["replaceAll"] false ToolArgCodec.bool "Replace all occurrences." },
  { name := "ensure_text"
    description := "Ensure text exists in a file, inserting it when necessary."
    params :=
      (fun vp oldNes newTxt cnt => .ailib (.ensureText vp oldNes newTxt cnt))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "old" editOldKeys ToolArgCodec.nonEmptyString oldStringDescription
        <*> req "new" editNewKeys ToolArgCodec.string newTextDescription
        <*> defaulted "count" [] 1 ToolArgCodec.nat countDescription },
  { name := "replace_regex"
    description := "Replace regular-expression matches in a file."
    params :=
      (fun vp patNes repl cnt => .ailib (.replaceRegex vp patNes repl cnt))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "pattern" patternKeys ToolArgCodec.nonEmptyString patternDescription
        <*> req "repl" ["new", "new_text"] ToolArgCodec.string "Replacement string."
        <*> defaulted "count" [] 1 ToolArgCodec.nat countDescription },
  { name := "insert_before"
    description := "Insert text before an anchor."
    params :=
      (fun vp anc txt => .ailib (.insertBefore vp anc txt))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "anchor" [] ToolArgCodec.nonEmptyString anchorDescription
        <*> req "text" ["content"] ToolArgCodec.nonEmptyString textDescription },
  { name := "insert_after"
    description := "Insert text after an anchor."
    params :=
      (fun vp anc txt => .ailib (.insertAfter vp anc txt))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "anchor" [] ToolArgCodec.nonEmptyString anchorDescription
        <*> req "text" ["content"] ToolArgCodec.nonEmptyString textDescription },
  { name := "write_new_file"
    description := "Create a new file."
    params :=
      (fun vp content skip => .ailib (.writeNewFile vp content skip))
        <$> req "path" pathKeys ToolArgCodec.validPath pathDescription
        <*> req "content" writeContentKeys ToolArgCodec.string contentDescription
        <*> defaulted "skip_if_exists" [] false ToolArgCodec.bool "Skip creation if the target file already exists." },

  -- Native ailib command / git / search / rust / lean / groq tools
  { name := "run"
    description := "Run a native command."
    params :=
      mapWithContext (fun defaultTimeout (cmdNes, tout, tail, chk, strip, quiet) =>
        .ailib (.run cmdNes (tout.getD defaultTimeout) tail chk strip quiet)) <|
      (fun cmdNes tout tail chk strip quiet => (cmdNes, tout, tail, chk, strip, quiet))
        <$> req "cmd" ["command"] ToolArgCodec.nonEmptyString "Command to execute."
        <*> opt "timeout" [] ToolArgCodec.timeoutDuration timeoutDescription
        <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
        <*> defaulted "check" [] false ToolArgCodec.bool checkDescription
        <*> defaulted "strip_ansi" [] true ToolArgCodec.bool "Whether to remove ANSI escape sequences from output."
        <*> defaulted "quiet" [] false ToolArgCodec.bool quietDescription },
  { name := "git"
    description := "Run a Git command."
    params :=
      (fun gargs tail chk rtk quiet => .ailib (.git gargs tail chk rtk quiet))
        <$> req "args" [] (ToolArgCodec.list ToolArgCodec.string) argsDescription
        <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
        <*> defaulted "check" [] false ToolArgCodec.bool checkDescription
        <*> opt "rtk" [] ToolArgCodec.bool rtkDescription
        <*> defaulted "quiet" [] false ToolArgCodec.bool quietDescription },
  { name := "git_branch"
    description := "Return the current Git branch."
    params := pure (.ailib .gitBranch) },
  { name := "git_rev"
    description := "Return the revision of a Git reference."
    params :=
      (fun ref => .ailib (.gitRev ref))
        <$> defaulted "ref" [] (nesStr "HEAD") ToolArgCodec.nonEmptyString "Git reference. Defaults to HEAD." },
  { name := "git_is_clean"
    description := "Check whether the Git working tree is clean."
    params := pure (.ailib .gitIsClean) },
  { name := "git_is_ancestor"
    description := "Check whether one Git revision is an ancestor of another."
    params :=
      (fun anc desc => .ailib (.gitIsAncestor anc desc))
        <$> req "ancestor" [] ToolArgCodec.nonEmptyString "Ancestor Git reference."
        <*> req "descendant" [] ToolArgCodec.nonEmptyString "Descendant Git reference." },
  { name := "rg"
    description := "Search using ripgrep."
    params := withFallback rgArgsParams grepPatternParams.decode },
  { name := "fd"
    description := "Find files and directories."
    params := withFallback fdArgsParams globPatternParams.decode },
  { name := "gh"
    description := "Run a GitHub CLI command."
    params :=
      (fun gargs tail chk rtk jo => .ailib (.gh gargs tail chk rtk jo))
        <$> req "args" [] (ToolArgCodec.list ToolArgCodec.string) argsDescription
        <*> defaulted "tail" [] 30 ToolArgCodec.nat tailDescription
        <*> defaulted "check" [] false ToolArgCodec.bool checkDescription
        <*> opt "rtk" [] ToolArgCodec.bool rtkDescription
        <*> defaulted "json_out" [] false ToolArgCodec.bool "Return structured JSON output." },
  { name := "cargo_test"
    description := "Run Cargo tests."
    params :=
      (fun pkgs extra => .ailib (.cargoTest pkgs extra))
        <$> defaulted "packages" [] [] (ToolArgCodec.list ToolArgCodec.string) packagesDescription
        <*> defaulted "extra" [] [] (ToolArgCodec.list ToolArgCodec.string) extraDescription },
  { name := "cargo_build"
    description := "Build Cargo packages."
    params :=
      (fun rel pkgs extra => .ailib (.cargoBuild rel pkgs extra))
        <$> defaulted "release" [] true ToolArgCodec.bool "Whether to build in release mode."
        <*> defaulted "packages" [] [] (ToolArgCodec.list ToolArgCodec.string) packagesDescription
        <*> defaulted "extra" [] [] (ToolArgCodec.list ToolArgCodec.string) extraDescription },
  { name := "cargo_check"
    description := "Check Cargo packages."
    params :=
      (fun pkgs extra => .ailib (.cargoCheck pkgs extra))
        <$> defaulted "packages" [] [] (ToolArgCodec.list ToolArgCodec.string) packagesDescription
        <*> defaulted "extra" [] [] (ToolArgCodec.list ToolArgCodec.string) extraDescription },
  { name := "cargo_clippy"
    description := "Run Clippy."
    params :=
      (fun pkgs extra => .ailib (.cargoClippy pkgs extra))
        <$> defaulted "packages" [] [] (ToolArgCodec.list ToolArgCodec.string) packagesDescription
        <*> defaulted "extra" [] [] (ToolArgCodec.list ToolArgCodec.string) extraDescription },
  { name := "rustfmt_check"
    description := "Check Rust formatting."
    params :=
      (fun rawPaths => .ailib (.rustfmtCheck (rawPaths.filterMap ValidFilePath.fromString?)))
        <$> defaulted "paths" [] [] (ToolArgCodec.list ToolArgCodec.string) "File paths to check." },
  { name := "patchelf_gui"
    description := "Patch the GUI binary."
    params :=
      (fun vp => .ailib (.patchelfGui vp))
        <$> defaultedPath "binary" ["path"] "target/release/wezterm-gui" "Binary path. Defaults to target/release/wezterm-gui." },
  { name := "lean_beam_ensure"
    description := "Ensure lean-beam is running for a project."
    params :=
      (fun vp tout => .ailib (.leanBeamEnsure vp tout))
        <$> defaultedPath "root" ["path"] "." rootDescription
        <*> defaulted "timeout" [] 15 ToolArgCodec.nat timeoutDescription },
  { name := "lean_beam_stop"
    description := "Stop lean-beam for a project."
    params :=
      (fun vp => .ailib (.leanBeamStop vp))
        <$> defaultedPath "root" ["path"] "." rootDescription },
  { name := "lean_beam"
    description := "Run a lean-beam command."
    params :=
      (fun bargs vp tail chk => .ailib (.leanBeam bargs vp tail chk))
        <$> req "args" [] (ToolArgCodec.list ToolArgCodec.string) argsDescription
        <*> defaultedPath "root" ["path"] "." rootDescription
        <*> defaulted "tail" [] 40 ToolArgCodec.nat tailDescription
        <*> defaulted "check" [] false ToolArgCodec.bool checkDescription },
  { name := "lean_lsp"
    description := "Invoke a Lean language-server tool."
    params :=
      (fun vp toolOpt argsJson tout => .ailib (.leanLsp toolOpt argsJson vp tout))
        <$> defaultedPath "root" ["path"] "." rootDescription
        <*> opt "tool" [] ToolArgCodec.nonEmptyString "Lean language-server tool name."
        <*> opt "arguments" [] ToolArgCodec.jsonObjectString "JSON object containing arguments passed to the selected tool."
        <*> defaulted "timeout" [] 60 ToolArgCodec.nat timeoutDescription },
  { name := "groq_chat"
    description := "Send a prompt to Groq."
    params :=
      (fun pr modelOpt maxTok => .ailib (.groqChat pr modelOpt maxTok))
        <$> req "prompt" ["message", "text"] ToolArgCodec.nonEmptyString "Prompt to send."
        <*> opt "model" [] ToolArgCodec.nonEmptyString modelDescription
        <*> defaulted "max_tokens" [] 4096 ToolArgCodec.nat "Maximum number of generated tokens." },
  { name := "groq_agent"
    description := "Run an autonomous Groq agent task."
    params :=
      (fun tk modelOpt cwdOpt steps ctout => .ailib (.groqAgent tk modelOpt cwdOpt steps ctout))
        <$> req "task" ["prompt"] ToolArgCodec.nonEmptyString "Task description for the agent."
        <*> opt "model" [] ToolArgCodec.nonEmptyString modelDescription
        <*> opt "cwd" [] ToolArgCodec.validPath "Working directory for the agent."
        <*> defaulted "max_steps" [] 20 ToolArgCodec.nat "Maximum number of agent steps."
        <*> defaulted "command_timeout" [] 300 ToolArgCodec.nat "Timeout in seconds for commands executed by the agent." },

  -- Convenience / compatibility tools
  { name := "list_dir"
    aliases := ["list_directory", "ls", "dir"]
    description := "List entries in a directory (defaults to the current directory)."
    params :=
      (fun target => .ailib (.fd ["--max-depth", "1", ".", target] 200 false))
        <$> defaulted "path" listPathKeys "." ToolArgCodec.string "Directory path." },
  { name := "grep"
    aliases := ["grep_search", "search_files"]
    description := "Search files for a regular expression using rg."
    params := withFallback grepPatternParams rgArgsParams.decode },
  { name := "glob"
    aliases := ["find_files"]
    description := "Find files matching a glob pattern."
    params := withFallback globPatternParams fdArgsParams.decode },
  { name := "pwd"
    description := "Return the current working directory."
    params := mapWithContext (fun timeout () =>
      .ailib (.run (nesStr "pwd") timeout 30 false true false)) (pure ()) }
]

-- ============================================================
-- Derived artifacts: decoder registry & Google AI declarations
-- ============================================================

def toolRegistry : Std.HashMap String (ValidMinutesDuration → Json → Except JsonDecodeError ToolCommand) :=
  allTools.foldl
    (fun acc spec =>
      let names := spec.name :: spec.aliases
      names.foldl (fun m k => m.insert k spec.params.decode) acc)
    {}

def googleAiFunctionDeclarations : Array Json :=
  allTools.toArray.map ToolSpec.toGoogleJson

end AiResponseParser.ToolsCodec
