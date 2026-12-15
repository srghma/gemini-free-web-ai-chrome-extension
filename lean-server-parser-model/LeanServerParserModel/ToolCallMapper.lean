import LeanServerParserModel.Types
import LeanServerParserModel.StringUtils
import LeanServerParserModel.JsonScan

namespace LeanServerParserModel

open Lean

private def defaultCommandTimeout : String := "1h"

private structure LangToolSpec where
  lang : CmdLang
  argKeys : List String

private def lookupLangTool (name : String) : Option LangToolSpec :=
  let bashKeys := ["command", "code", "script"]
  let pyKeys := ["code", "script", "command"]
  match name with
  | "bash" | "shell" | "execute" | "exec" | "run" | "run_command"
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
  "delete_file", "delete", "deletefile", "rm", "remove_file", "unlink"
]
private def cdTools : List String := ["cd", "change_dir", "chdir"]
private def readTools : List String := ["read_file", "read", "view_file", "cat"]
private def editTools : List String := ["edit_file", "str_replace", "replace", "replace_in_file"]
private def listTools : List String := ["list_dir", "list_directory", "ls", "dir"]
private def grepTools : List String := ["grep", "grep_search", "search_files"]
private def globTools : List String := ["glob", "find_files"]
private def pwdTools : List String := ["pwd"]

private def pathKeys : List String := ["path", "file_path", "filepath", "file", "target_file"]
private def writeContentKeys : List String := ["content", "text", "data", "contents"]
private def cdPathKeys : List String := ["path", "dir", "directory", "target"]
private def listPathKeys : List String := [
  "path", "dir_path", "directory", "dir", "target", "target_directory"
]
private def editOldKeys : List String := [
  "old_string", "old_str", "old_text", "old", "search", "target_content", "TargetContent"
]
private def editNewKeys : List String := [
  "new_string", "new_str", "new_text", "new", "replace", "replacement_content", "ReplacementContent"
]
private def patternKeys : List String := ["pattern", "query", "regex", "glob", "text"]

private def pickString (args : Json) (keys : List String) (allowEmpty : Bool := false) : Option String :=
  keys.findSome? fun k =>
    match getField? args k with
    | some (.str s) => if allowEmpty || !s.isEmpty then some s else none
    | _ => none

private def orderedJsonObjStr (pairs : List (String × Json)) : String :=
  let entries := pairs.map fun (k, v) => (Json.str k).compress ++ ":" ++ v.compress
  "{" ++ joinWith "," entries ++ "}"

private def pyJsonCmd (payloadStr : String) (body : String) : ParsedCommand :=
  let code := s!"import json\n_p = json.loads({(Json.str payloadStr).compress})\n{body}"
  { lang := .python, timeout := defaultCommandTimeout, code := code, rawTrigger := "EXECUTE", path := "" }

def toolCallToCommand (call : ToolCall) : Option ParsedCommand :=
  let name := toLowerAscii (trimStr call.name)
  match parseJsonSafe call.arguments with
  | none => none
  | some args =>
    if !isJsonObj args then none
    else match lookupLangTool name with
    | some spec =>
      match pickString args spec.argKeys with
      | none => none
      | some code =>
        let timeout := match pickString args ["timeout"] with | some t => t | none => defaultCommandTimeout
        some { lang := spec.lang, timeout := timeout, code := code, rawTrigger := "EXECUTE", path := "" }
    | none =>
      if writeTools.contains name then
        match pickString args pathKeys, pickString args writeContentKeys true with
        | some p, some c =>
          some { lang := .writeFile, timeout := "10s", code := c, rawTrigger := "WRITE", path := p }
        | _, _ => none
      else if deleteTools.contains name then
        match pickString args pathKeys with
        | some p =>
          some { lang := .deleteFile, timeout := "10s", code := "", rawTrigger := "DELETE", path := p }
        | none => none
      else if cdTools.contains name then
        match pickString args cdPathKeys with
        | some p =>
          some { lang := .cd, timeout := "10s", code := p, rawTrigger := "CD", path := "" }
        | none => none
      else if readTools.contains name then
        match pickString args pathKeys with
        | none => none
        | some p =>
          let offVal := match firstSomeOpt [getField? args "offset", getField? args "start_line"] with | some v => v | none => Json.null
          let limVal := match getField? args "limit" with | some v => v | none => Json.null
          let endVal := match getField? args "end_line" with | some v => v | none => Json.null
          let payload := orderedJsonObjStr [
            ("path", Json.str p),
            ("offset", offVal),
            ("limit", limVal),
            ("end_line", endVal)
          ]
          let body := joinWith "\n" [
            "with open(_p[\"path\"], \"r\", encoding=\"utf-8\", errors=\"replace\") as _f:",
            "    _lines = _f.readlines()",
            "_off = max(1, int(_p[\"offset\"])) if _p.get(\"offset\") is not None else 1",
            "_lim = int(_p[\"limit\"]) if _p.get(\"limit\") is not None else None",
            "_end = (_off - 1 + _lim) if _lim is not None else (int(_p[\"end_line\"]) if _p.get(\"end_line\") is not None else len(_lines))",
            "sys.stdout.write(\"\".join(_lines[_off - 1 : _end]))"
          ]
          some (pyJsonCmd payload body)
      else if editTools.contains name then
        match pickString args pathKeys, pickString args editOldKeys, pickString args editNewKeys true with
        | some p, some oldTxt, some newTxt =>
          let repAll := match getField? args "replace_all" with
            | some (.bool b) => b
            | some .null => false
            | some (.str s) => !s.isEmpty
            | some _ => true
            | none => false
          let payload := orderedJsonObjStr [
            ("path", Json.str p),
            ("old", Json.str oldTxt),
            ("new", Json.str newTxt),
            ("replace_all", Json.bool repAll)
          ]
          let body := joinWith "\n" [
            "_txt = Path(_p[\"path\"]).read_text(encoding=\"utf-8\")",
            "_cnt = _txt.count(_p[\"old\"])",
            "if _cnt == 0:",
            "    raise SystemExit(f\"edit_file: old_string not found in {_p['path']}\")",
            "if _cnt > 1 and not _p.get(\"replace_all\"):",
            "    raise SystemExit(f\"edit_file: old_string matched {_cnt} times in {_p['path']}\")",
            "_updated = _txt.replace(_p[\"old\"], _p[\"new\"]) if _p.get(\"replace_all\") else _txt.replace(_p[\"old\"], _p[\"new\"], 1)",
            "Path(_p[\"path\"]).write_text(_updated, encoding=\"utf-8\")",
            "print(f\"Updated {_p['path']}\")"
          ]
          some (pyJsonCmd payload body)
        | _, _, _ => none
      else if listTools.contains name then
        let target := match pickString args listPathKeys with | some p => p | none => "."
        let payload := orderedJsonObjStr [("path", Json.str target)]
        let body := joinWith "\n" [
          "for _e in sorted(Path(_p[\"path\"]).iterdir(), key=lambda x: x.name):",
          "    print(f\"{_e.name}/\" if _e.is_dir() else _e.name)"
        ]
        some (pyJsonCmd payload body)
      else if grepTools.contains name then
        match pickString args patternKeys with
        | none => none
        | some pat =>
          let target := match pickString args listPathKeys with | some p => p | none => "."
          let payload := orderedJsonObjStr [("pattern", Json.str pat), ("path", Json.str target)]
          let body := joinWith "\n" [
            "import shutil, subprocess",
            "if shutil.which(\"rg\"):",
            "    _rc = subprocess.run([\"rg\", \"-n\", \"--no-heading\", _p[\"pattern\"], _p[\"path\"]]).returncode",
            "    if _rc not in (0, 1): raise SystemExit(_rc)",
            "else:",
            "    import re",
            "    _rx = re.compile(_p[\"pattern\"])",
            "    for _f in sorted(Path(_p[\"path\"]).rglob(\"*\")):",
            "        if _f.is_file():",
            "            for _i, _l in enumerate(_f.read_text(errors=\"replace\").splitlines(), 1):",
            "                if _rx.search(_l): print(f\"{_f}:{_i}:{_l}\")"
          ]
          some (pyJsonCmd payload body)
      else if globTools.contains name then
        match pickString args patternKeys with
        | none => none
        | some pat =>
          let target := match pickString args listPathKeys with | some p => p | none => "."
          let payload := orderedJsonObjStr [("pattern", Json.str pat), ("path", Json.str target)]
          let body := "for _m in sorted(Path(_p[\"path\"]).glob(_p[\"pattern\"])): print(_m)"
          some (pyJsonCmd payload body)
      else if pwdTools.contains name then
        some { lang := .python, timeout := defaultCommandTimeout, code := "print(os.getcwd())", rawTrigger := "EXECUTE", path := "" }
      else none

def toolCallsToCommands (calls : List ToolCall) : List ParsedCommand :=
  calls.filterMap toolCallToCommand

def parseToolCallCommandsFromTurn (chat : String) (tokens : List ResponseToken) : List ParsedCommand :=
  if chat.isEmpty then []
  else
    let parsed := parseToolCallsFromTokens chat tokens
    match parsed.toolCalls with
    | none => []
    | some calls => toolCallsToCommands calls

end LeanServerParserModel
