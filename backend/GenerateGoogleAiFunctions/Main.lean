import Lean
import AiResponseParser.Types

open Lean

namespace GenerateGoogleAiFunctions

private partial def collectFields : Expr → Array (Name × Expr)
  | .forallE name domain body _ =>
      #[(name, domain)] ++ collectFields body
  | _ => #[]

private def lastName : Name → String
  | .str _ name => name
  | .num _ number => toString number
  | .anonymous => ""

private def snakeCase (value : String) : String := Id.run do
  let mut result := ""
  for c in value.toList do
    if c.isUpper then
      result := result.push '_'
      result := result.push c.toLower
    else
      result := result.push c
  return result

private def stripOptional : Expr → Expr
  | .app (.app (.const ``optParam _) typ) _ => stripOptional typ
  | .app (.const ``Option _) typ => stripOptional typ
  | typ => typ

private def isOptionalParam (typ : Expr) : Bool :=
  match typ with
  | .app (.app (.const ``optParam _) _) _ => true
  | .app (.const ``Option _) _ => true
  | _ => false

private partial def schemaTypePairs (typ : Expr) : List (String × Json) := Id.run do
  let typ := stripOptional typ
  match typ with
  | .app (.const ``List _) element =>
      return [
        ("type", Json.str "ARRAY"),
        ("items", Json.mkObj (schemaTypePairs element))
      ]
  | .app (.const ``Array _) element =>
      return [
        ("type", Json.str "ARRAY"),
        ("items", Json.mkObj (schemaTypePairs element))
      ]
  | .const name _ =>
      let jsonType :=
        if name == ``Nat || name == ``Int || name == ``UInt32 then
          "INTEGER"
        else if name == ``Bool then
          "BOOLEAN"
        else if name == ``Lean.Json then
          "OBJECT"
        else
          "STRING"
      return [("type", Json.str jsonType)]
  | .app (.app (.const ``Sum _) _) _ =>
      return [("type", Json.str "STRING")]
  | _ =>
      return [("type", Json.str "STRING")]

private def fieldNameFor (ctor field : String) : String :=
  match ctor, field with
  | "write", "code" => "content"
  | "showLines", "fromLine" => "offset"
  | "showLines", "toLine" => "limit"
  | "replaceText", "old" => "old_string"
  | "replaceText", "new" => "new_string"
  | "leanLsp", "argumentsJson" => "arguments"
  | _, "timeoutSec" => "timeout"
  | "groqAgent", "commandTimeoutSec" => "command_timeout"
  | _, _ => snakeCase field

private def mapperMakesOptional (ctor field : String) : Bool :=
  (ctor == "execute" && field == "timeout") ||
  (ctor == "write" && field == "language") ||
  (ctor == "showLines" && (field == "fromLine" || field == "toLine")) ||
  (ctor == "gitRev" && field == "ref") ||
  (ctor == "patchelfGui" && field == "binary") ||
  ((ctor == "leanBeamEnsure" || ctor == "leanBeamStop" ||
    ctor == "leanBeam" || ctor == "leanLsp") && field == "root")

private def fieldDescription (name : String) : String :=
  match name with
  | "path" => "File or directory path."
  | "content" => "Complete content to write to the file."
  | "code" => "Code to execute."
  | "command" => "Shell command to execute."
  | "cmd" => "Command to execute."
  | "timeout" => "Execution timeout. Use a duration string for language execution or integer seconds for native commands."
  | "offset" => "1-indexed starting line."
  | "limit" => "Maximum number of lines to read."
  | "from_line" => "1-indexed first line."
  | "to_line" => "Last line, inclusive."
  | "pattern" => "Search pattern, regular expression, or glob."
  | "before" => "Number of context lines before a match."
  | "after" => "Number of context lines after a match."
  | "regex" => "Whether the pattern should be interpreted as a regular expression."
  | "numbered" => "Whether to include line numbers."
  | "unique" => "Require a unique match."
  | "new_text" => "Replacement text."
  | "old_string" => "Existing text to find."
  | "new_string" => "Replacement text."
  | "expect_start" => "Optional expected beginning of the original text."
  | "expect_end" => "Optional expected ending of the original text."
  | "start_anchor" => "Starting anchor delimiting the replacement region."
  | "end_anchor" => "Ending anchor delimiting the replacement region."
  | "inclusive" => "Whether the anchors themselves are included in the replacement."
  | "count" => "Maximum number of replacements. Zero means replace all."
  | "replace_all" => "Replace all occurrences."
  | "anchor" => "Text used to locate the insertion point."
  | "text" => "Text to insert."
  | "skip_if_exists" => "Skip creation if the target file already exists."
  | "args" => "List of command-line arguments."
  | "tail" => "Maximum number of output lines to return."
  | "check" => "Whether to treat a non-zero exit code as an error."
  | "strip_ansi" => "Whether to remove ANSI escape sequences from output."
  | "quiet" => "Suppress unnecessary command output."
  | "rtk" => "Whether to use rtk."
  | "ref" => "Git reference. Defaults to HEAD."
  | "ancestor" => "Ancestor Git reference."
  | "descendant" => "Descendant Git reference."
  | "packages" => "Cargo package selection."
  | "extra" => "Additional arguments passed to Cargo."
  | "release" => "Whether to build in release mode."
  | "paths" => "File paths to check."
  | "binary" => "Binary path. Defaults to target/release/wezterm-gui."
  | "root" => "Project root directory. Defaults to the current directory."
  | "tool" => "Lean language-server tool name."
  | "arguments" => "JSON object containing arguments passed to the selected tool."
  | "max_tokens" => "Maximum number of generated tokens."
  | "prompt" => "Prompt to send."
  | "model" => "Model identifier."
  | "task" => "Task description for the agent."
  | "cwd" => "Working directory for the agent."
  | "max_steps" => "Maximum number of agent steps."
  | "command_timeout" => "Timeout in seconds for commands executed by the agent."
  | _ => s!"Value for {name}."

private def toolDescription (name : String) : String :=
  match name with
  | "bash" => "Run a bash command in the current working directory and return stdout/stderr."
  | "python" => "Run Python code in the current working directory. os, sys, pathlib.Path and ailib are pre-imported."
  | "node" => "Run JavaScript code using Node.js."
  | "bun" => "Run TypeScript or JavaScript code using Bun."
  | "write_file" => "Create or overwrite a file."
  | "read_file" => "Read file contents, optionally selecting a range of lines."
  | "edit_file" => "Replace matching text in an existing file."
  | "delete_file" => "Delete a file."
  | "cd" => "Change the persistent working directory."
  | "list_dir" => "List entries in a directory."
  | "grep" => "Search files for a regular expression using rg."
  | "glob" => "Find files matching a glob pattern."
  | "pwd" => "Return the current working directory."
  | "show_match" => "Find matching text in a file and display surrounding context."
  | "find_lines" => "Find all line numbers matching a pattern."
  | "find_line" => "Find a matching line, optionally requiring a unique result."
  | "replace_lines" => "Replace a specified range of lines in a file."
  | "remove_lines" => "Remove a specified range of lines from a file."
  | "replace_between" => "Replace text between two anchors."
  | "ensure_text" => "Ensure text exists in a file, inserting it when necessary."
  | "replace_regex" => "Replace regular-expression matches in a file."
  | "insert_before" => "Insert text before an anchor."
  | "insert_after" => "Insert text after an anchor."
  | "write_new_file" => "Create a new file."
  | "git" => "Run a Git command."
  | "git_branch" => "Return the current Git branch."
  | "git_rev" => "Return the revision of a Git reference."
  | "git_is_clean" => "Check whether the Git working tree is clean."
  | "git_is_ancestor" => "Check whether one Git revision is an ancestor of another."
  | "rg" => "Search using ripgrep."
  | "fd" => "Find files and directories."
  | "gh" => "Run a GitHub CLI command."
  | "cargo_test" => "Run Cargo tests."
  | "cargo_build" => "Build Cargo packages."
  | "cargo_check" => "Check Cargo packages."
  | "cargo_clippy" => "Run Clippy."
  | "rustfmt_check" => "Check Rust formatting."
  | "patchelf_gui" => "Patch the GUI binary."
  | "lean_beam_ensure" => "Ensure lean-beam is running for a project."
  | "lean_beam_stop" => "Stop lean-beam for a project."
  | "lean_beam" => "Run a lean-beam command."
  | "lean_lsp" => "Invoke a Lean language-server tool."
  | "groq_chat" => "Send a prompt to Groq."
  | "groq_agent" => "Run an autonomous Groq agent task."
  | _ => s!"Run the {name} operation."

private def makeToolDecl
    (name description : String)
    (properties : List (String × Json))
    (required : Array Json) : Json :=
  Json.mkObj [
    ("name", Json.str name),
    ("description", Json.str description),
    ("parameters", Json.mkObj [
      ("type", Json.str "OBJECT"),
      ("properties", Json.mkObj properties),
      ("required", Json.arr required)
    ])
  ]

private def declarationFromCtor (ctorName : Name) (publicName : String) :
    CoreM Json := do
  let ctor ← getConstInfoCtor ctorName
  let ctorShort := lastName ctorName
  let mut properties : List (String × Json) := []
  let mut required : Array Json := #[]

  for (field, typ) in collectFields ctor.type do
    let fieldShort := field.toString
    if ctorShort == "execute" && fieldShort == "language" then
      continue

    let key := fieldNameFor ctorShort fieldShort
    let typePairs :=
      if ctorShort == "leanLsp" && fieldShort == "argumentsJson" then
        [("type", Json.str "OBJECT")]
      else
        schemaTypePairs typ

    let property := Json.mkObj (
      typePairs ++ [("description", Json.str (fieldDescription key))]
    )
    properties := properties ++ [(key, property)]

    let optional :=
      isOptionalParam typ || mapperMakesOptional ctorShort fieldShort
    if !optional then
      required := required.push (Json.str key)

  -- Keep the existing edit_file interface while deriving its actual
  -- old/new/count parameter types from replaceText.
  if ctorShort == "replaceText" then
    properties := properties ++ [
      ("replace_all", Json.mkObj [
        ("type", Json.str "BOOLEAN"),
        ("description", Json.str (fieldDescription "replace_all"))
      ])
    ]

  return makeToolDecl publicName (toolDescription publicName) properties required

private def manualTool
    (name description : String)
    (fields : Array (String × String × String × Bool)) : Json := Id.run do
  let mut properties : List (String × Json) := []
  let mut required : Array Json := #[]

  for (field, typ, description, isRequired) in fields do
    properties := properties ++ [
      (field, Json.mkObj [
        ("type", Json.str typ),
        ("description", Json.str description)
      ])
    ]
    if isRequired then
      required := required.push (Json.str field)

  return makeToolDecl name description properties required

private def ailibToolNames : List (String × String) := [
  ("showLines", "read_file"),
  ("showMatch", "show_match"),
  ("findLines", "find_lines"),
  ("findLine", "find_line"),
  ("replaceLines", "replace_lines"),
  ("removeLines", "remove_lines"),
  ("rm", "rm"),
  ("replaceBetween", "replace_between"),
  ("replaceText", "edit_file"),
  ("ensureText", "ensure_text"),
  ("replaceRegex", "replace_regex"),
  ("insertBefore", "insert_before"),
  ("insertAfter", "insert_after"),
  ("writeNewFile", "write_new_file"),
  ("run", "run"),
  ("git", "git"),
  ("gitBranch", "git_branch"),
  ("gitRev", "git_rev"),
  ("gitIsClean", "git_is_clean"),
  ("gitIsAncestor", "git_is_ancestor"),
  ("rg", "rg"),
  ("fd", "fd"),
  ("gh", "gh"),
  ("cargoTest", "cargo_test"),
  ("cargoBuild", "cargo_build"),
  ("cargoCheck", "cargo_check"),
  ("cargoClippy", "cargo_clippy"),
  ("rustfmtCheck", "rustfmt_check"),
  ("patchelfGui", "patchelf_gui"),
  ("leanBeamEnsure", "lean_beam_ensure"),
  ("leanBeamStop", "lean_beam_stop"),
  ("leanBeam", "lean_beam"),
  ("leanLsp", "lean_lsp"),
  ("groqChat", "groq_chat"),
  ("groqAgent", "groq_agent")
]

private def buildDeclarations : CoreM (Array Json) := do
  let commandInfo ← getConstInfoInduct ``AiResponseParser.Command
  let languageInfo ← getConstInfoInduct ``AiResponseParser.ExecLang
  let ailibInfo ← getConstInfoInduct ``AiResponseParser.AilibCommand

  let mut declarations : Array Json := #[]

  -- Command.execute is exposed once per reflected ExecLang constructor.
  for ctorName in commandInfo.ctors do
    let short := lastName ctorName
    match short with
    | "execute" =>
        for langCtor in languageInfo.ctors do
          let langName := lastName langCtor
          declarations := declarations.push
            (← declarationFromCtor ctorName langName)
    | "write" =>
        declarations := declarations.push
          (← declarationFromCtor ctorName "write_file")
    | "delete" =>
        declarations := declarations.push
          (← declarationFromCtor ctorName "delete_file")
    | "cd" =>
        declarations := declarations.push
          (← declarationFromCtor ctorName "cd")
    | _ =>
        throwError "No Google function mapping for Command constructor {ctorName}"

  -- Every AilibCommand constructor must have a public name.
  for ctorName in ailibInfo.ctors do
    let short := lastName ctorName
    match ailibToolNames.find? (fun entry => entry.1 == short) with
    | none =>
        throwError "Missing Google function mapping for AilibCommand constructor {ctorName}"
    | some (_, publicName) =>
        declarations := declarations.push
          (← declarationFromCtor ctorName publicName)

  -- Compatibility aliases accepted by ToolCallMapper but not represented
  -- by standalone constructors.
  declarations := declarations.push <| manualTool "list_dir"
    "List entries in a directory (defaults to the current directory)."
    #[
      ("path", "STRING", "Directory path.", false)
    ]

  declarations := declarations.push <| manualTool "grep"
    "Search files for a regular expression using rg."
    #[
      ("pattern", "STRING", "Regular expression pattern to search for.", true),
      ("path", "STRING", "File or directory to search (defaults to '.').", false),
      ("tail", "INTEGER", "Maximum number of output lines.", false),
      ("check", "BOOLEAN", "Whether a non-zero exit code is an error.", false)
    ]

  declarations := declarations.push <| manualTool "glob"
    "Find files matching a glob pattern."
    #[
      ("pattern", "STRING", "Glob pattern, e.g. '**/*.ts'.", true),
      ("path", "STRING", "Root directory (defaults to '.').", false),
      ("tail", "INTEGER", "Maximum number of output lines.", false),
      ("check", "BOOLEAN", "Whether a non-zero exit code is an error.", false)
    ]

  declarations := declarations.push <| manualTool "pwd"
    "Return the current working directory."
    #[]

  -- Detect stale mappings and accidental duplicate public names.
  if ailibInfo.ctors.length != ailibToolNames.length then
    throwError "AilibCommand constructor count ({ailibInfo.ctors.length}) differs from mapping count ({ailibToolNames.length})"

  let mut seen : List String := []
  for declaration in declarations do
    match declaration.getObjVal? "name" with
    | .ok (.str name) =>
        if seen.contains name then
          throwError "Duplicate generated Google function name: {name}"
        seen := name :: seen
    | .ok _ =>
        throwError "Generated declaration has a missing or non-string name"
    | .error err =>
        throwError "Generated declaration has no valid name: {err}"

  return declarations

end GenerateGoogleAiFunctions

def main (args : List String) : IO UInt32 := do
  if args.length > 1 then
    IO.eprintln "Usage: generate-google-ai-functions [output.json]"
    return 2

  let outPath : System.FilePath := match args with
    | [path] => path
    | _ => "google-ai-functions.json"

  let sysroot ← Lean.findSysroot
  Lean.initSearchPath sysroot

  let env ← Lean.importModules
    #[{ module := `AiResponseParser.Types }] {}

  let ctx : Lean.Core.Context := {
    toCold := {
      fileName := "<generate-google-ai-functions>"
      fileMap := Lean.FileMap.ofString ""
    }
  }
  let state : Lean.Core.State := { env := env }

  let (declarations, _) ←
    GenerateGoogleAiFunctions.buildDeclarations.toIO ctx state

  let jsonStr := (Lean.Json.arr declarations).pretty ++ "\n"
  IO.FS.writeFile outPath jsonStr

  IO.println s!"Wrote {declarations.size} declarations to {outPath}"
  return 0
