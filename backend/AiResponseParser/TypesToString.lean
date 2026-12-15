import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic
import LeanServerParserModel.ValidMinutesDuration
import LeanServerParserModel.ValidFilePath
import LeanServerParserModel.Types
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open NonEmpty.String
open NonEmpty.ListCorrectByConstruction

def ExecLang.toString : ExecLang → String
  | .python => "python"
  | .bash => "bash"
  | .bun => "bun"
  | .node => "node"

instance : ToString ExecLang where
  toString := ExecLang.toString

def ExecLang.ofString? (raw : String) : Option ExecLang :=
  match raw.trimAscii.toString.toLower with
  | "python" | "py" | "python3" => some .python
  | "bash" | "sh" | "shell" | "zsh" => some .bash
  | "bun" | "ts" | "typescript" | "js" | "javascript" => some .bun
  | "node" | "nodejs" => some .node
  | _ => none


def MaybeExecLang.toString : MaybeExecLang → String
  | .inl el => el.toString
  | .inr str => if str.isEmpty then "unknown" else str

instance : ToString MaybeExecLang where
  toString := MaybeExecLang.toString

def MaybeExecLang.ofString (raw : String) : MaybeExecLang :=
  let low := raw.trimAscii.toString.toLower
  match ExecLang.ofString? low with
  | some el => .inl el
  | none =>
    match low with
    | "" => .inr ""
    | "md" | "markdown" => .inr "markdown"
    | "txt" | "plaintext" | "text" => .inr "text"
    | "tool_calls" | "toolcalls" => .inr "tool_calls"
    | other => .inr other
def JsonPath.toString (p : JsonPath) : String :=
  "$" ++ String.join (p.map fun
    | .key k => s!".{k.toString}"
    | .index i => s!"[{i}]")

instance : ToString JsonPath where
  toString := JsonPath.toString

def UnsupportedToolReason.toString : UnsupportedToolReason → String
  | .unknownTool name => s!"unknown_tool({name.toString})"
  | .missingArgument arg => s!"missing_argument({arg.toString})"
  | .invalidArgument arg exp => s!"invalid_argument({arg.toString}, expected={exp.toString})"
  | .invalidFilePath raw => s!"invalid_file_path({repr raw})"
  | .emptyCode => "empty_code"
  | .malformedArguments => "malformed_arguments"

instance : ToString UnsupportedToolReason where
  toString := UnsupportedToolReason.toString

-- ============================================================
-- Pretty ToString formatting for golden `expected` files
-- ============================================================

private def indentBlock (prefixStr : String) (text : String) : String :=
  if text.isEmpty then ""
  else
    let prefixTrimmed := trimRightStr prefixStr
    let lines := (text.replace "\r\n" "\n").splitOn "\n"
    String.intercalate "\n" (lines.map (fun l =>
      if l.isEmpty then prefixTrimmed else s!"{prefixStr}{l}"))

private def formatCommand (bullet : String) (bodyPrefix : String) : Command → String
  | .execute lang code timeout =>
      let tStr := if timeout == ValidMinutesDuration.default1h then "" else s!", timeout={timeout}"
      s!"{bullet} execute({lang}{tStr})\n" ++ indentBlock bodyPrefix code.toString
  | .write path code lang =>
      let lStr := match lang with
        | .inr "" => ""
        | .inr "text" => ""
        | _ => s!", lang={lang}"
      s!"{bullet} write({repr path.path.toString}{lStr})\n" ++ indentBlock bodyPrefix code.toString
  | .cd path =>
      s!"{bullet} cd {repr path.path.toString}"
  | .delete path =>
      s!"{bullet} delete {repr path.path.toString}"

instance : ToString Command where
  toString := formatCommand "-" "  | "

private def formatAilibCommand (bullet : String) (bodyPrefix : String) : AilibCommand → String
  | .showLines p fromL toL num =>
      s!"{bullet} ailib.show_lines({repr p.path.toString}, {fromL}, {toL}, numbered={num})"
  | .showMatch p pat bef aft rx num =>
      s!"{bullet} ailib.show_match({repr p.path.toString}, {repr pat.toString}, before={bef}, after={aft}, regex={rx}, numbered={num})"
  | .findLines p pat rx =>
      s!"{bullet} ailib.find_lines({repr p.path.toString}, {repr pat.toString}, regex={rx})"
  | .findLine p pat rx uniq =>
      s!"{bullet} ailib.find_line({repr p.path.toString}, {repr pat.toString}, regex={rx}, unique={uniq})"
  | .replaceLines p fromL toL newTxt _ _ =>
      let hdr := s!"{bullet} ailib.replace_lines({repr p.path.toString}, {fromL}, {toL})"
      if newTxt.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix newTxt
  | .removeLines p fromL toL _ _ =>
      s!"{bullet} ailib.remove_lines({repr p.path.toString}, {fromL}, {toL})"
  | .rm p =>
      s!"{bullet} ailib.rm({repr p.path.toString})"
  | .replaceBetween p sA eA newTxt incl =>
      let hdr := s!"{bullet} ailib.replace_between({repr p.path.toString}, {repr sA.toString}, {repr eA.toString}, inclusive={incl})"
      if newTxt.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix newTxt
  | .replaceText p oldTxt newTxt cnt =>
      let hdr := s!"{bullet} ailib.replace_text({repr p.path.toString}, {repr oldTxt.toString}, count={cnt})"
      if newTxt.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix newTxt
  | .ensureText p oldTxt newTxt cnt =>
      let hdr := s!"{bullet} ailib.ensure_text({repr p.path.toString}, {repr oldTxt.toString}, count={cnt})"
      if newTxt.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix newTxt
  | .replaceRegex p pat repl cnt =>
      let hdr := s!"{bullet} ailib.replace_regex({repr p.path.toString}, {repr pat.toString}, count={cnt})"
      if repl.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix repl
  | .insertBefore p anc txt =>
      s!"{bullet} ailib.insert_before({repr p.path.toString}, {repr anc.toString})\n" ++ indentBlock bodyPrefix txt.toString
  | .insertAfter p anc txt =>
      s!"{bullet} ailib.insert_after({repr p.path.toString}, {repr anc.toString})\n" ++ indentBlock bodyPrefix txt.toString
  | .writeNewFile p content skip =>
      let hdr := s!"{bullet} ailib.write_new_file({repr p.path.toString}, skip_if_exists={skip})"
      if content.isEmpty then hdr else hdr ++ "\n" ++ indentBlock bodyPrefix content
  | .run cmd timeoutSec tail chk strip quiet =>
      s!"{bullet} ailib.run({repr cmd.toString}, timeout={timeoutSec}, tail={tail}, check={chk}, strip_ansi={strip}, quiet={quiet})"
  | .git args tail chk rtk quiet =>
      s!"{bullet} ailib.git({repr args}, tail={tail}, check={chk}, rtk={repr rtk}, quiet={quiet})"
  | .gitBranch => s!"{bullet} ailib.git_branch()"
  | .gitRev ref => s!"{bullet} ailib.git_rev({repr ref.toString})"
  | .gitIsClean => s!"{bullet} ailib.git_is_clean()"
  | .gitIsAncestor a d => s!"{bullet} ailib.git_is_ancestor({repr a.toString}, {repr d.toString})"
  | .rg args tail chk => s!"{bullet} ailib.rg({repr args}, tail={tail}, check={chk})"
  | .fd args tail chk => s!"{bullet} ailib.fd({repr args}, tail={tail}, check={chk})"
  | .gh args tail chk rtk jsonOut => s!"{bullet} ailib.gh({repr args}, tail={tail}, check={chk}, rtk={repr rtk}, json_out={jsonOut})"
  | .cargoTest pkgs extra => s!"{bullet} ailib.cargo_test(packages={repr pkgs}, extra={repr extra})"
  | .cargoBuild rel pkgs extra => s!"{bullet} ailib.cargo_build(release={rel}, packages={repr pkgs}, extra={repr extra})"
  | .cargoCheck pkgs extra => s!"{bullet} ailib.cargo_check(packages={repr pkgs}, extra={repr extra})"
  | .cargoClippy pkgs extra => s!"{bullet} ailib.cargo_clippy(packages={repr pkgs}, extra={repr extra})"
  | .rustfmtCheck paths => s!"{bullet} ailib.rustfmt_check({repr (paths.map (·.path.toString))})"
  | .patchelfGui bin => s!"{bullet} ailib.patchelf_gui({repr bin.path.toString})"
  | .leanBeamEnsure root timeoutSec => s!"{bullet} ailib.lean_beam_ensure({repr root.path.toString}, timeout={timeoutSec})"
  | .leanBeamStop root => s!"{bullet} ailib.lean_beam_stop({repr root.path.toString})"
  | .leanBeam args root tail chk => s!"{bullet} ailib.lean_beam({repr args}, root={repr root.path.toString}, tail={tail}, check={chk})"
  | .leanLsp tool argsJson root timeoutSec => s!"{bullet} ailib.lean_lsp(tool={repr (tool.map (·.toString))}, args={repr argsJson}, root={repr root.path.toString}, timeout={timeoutSec})"
  | .groqChat prompt model maxTok => s!"{bullet} ailib.groq_chat({repr prompt.toString}, model={repr (model.map (·.toString))}, max_tokens={maxTok})"
  | .groqAgent task model cwd maxSteps cmdTimeout => s!"{bullet} ailib.groq_agent({repr task.toString}, model={repr (model.map (·.toString))}, cwd={repr (cwd.map (·.path.toString))}, max_steps={maxSteps}, timeout={cmdTimeout})"

private def formatToolEntry : Sum ToolCommand UnsupportedToolCommand → String
  | .inl (.core cmd) => formatCommand "  *" "    | " cmd
  | .inl (.ailib cmd) => formatAilibCommand "  *" "    | " cmd
  | .inr err =>
      let nStr := match err.name with | some n => s!", name={repr n.toString}" | none => ""
      s!"  ! unsupported(path={err.path}{nStr}, reason={err.reason})"

private def formatSegment : Segment → String
  | .markdown text =>
      "- markdown\n" ++ indentBlock "  | " text.toString
  | .code lang code path =>
      let pathStr := match path with | some p => s!", path={repr p.path.toString}" | none => ""
      s!"- code({lang}{pathStr})\n" ++ indentBlock "  | " code.toString
  | .command cmd =>
      formatCommand "-" "  | " cmd
  | .toolCalls cmds =>
      let lines := (cmds.head :: cmds.tail).map formatToolEntry
      "- tool_calls\n" ++ String.intercalate "\n" lines
  | .ignorePrev =>
      "- ignore_prev"

instance : ToString Segment where
  toString := formatSegment

private def formatErroredSegment : ErroredSegment → String
  | .unterminatedFence fl body =>
      let hdr := s!"! error(unterminated_fence({fl}))"
      if body.isEmpty then hdr else hdr ++ "\n" ++ indentBlock "  | " body
  | .unterminatedCodeBlock lang body =>
      let hdr := s!"! error(unterminated_code_block({lang}))"
      if body.isEmpty then hdr else hdr ++ "\n" ++ indentBlock "  | " body
  | .unterminatedXmlTag tag body =>
      let hdr := s!"! error(unterminated_xml_tag({tag.toString}))"
      if body.isEmpty then hdr else hdr ++ "\n" ++ indentBlock "  | " body
  | .emptyCodeBlock lang =>
      s!"! error(empty_code_block({lang}))"
  | .emptyToolCalls =>
      "! error(empty_tool_calls)"
  | .invalidCommand reason raw =>
      s!"! error(invalid_command({reason.toString}))\n" ++ indentBlock "  | " raw.toString
  | .unterminatedXmlTagOfExecuteCommand lang body =>
    let hdr := s!"! error(unterminated_xml_tag_of_execute_command({lang}))"
    if body.isEmpty then hdr else hdr ++ "\n" ++ indentBlock "  | " body

instance : ToString ErroredSegment where
  toString := formatErroredSegment

def formatParseResult (res : ParseResult) : String :=
  if res.isEmpty then "empty_input"
  else
    String.intercalate "\n" <| res.map fun
      | .ok seg => formatSegment seg
      | .error err => formatErroredSegment err

end LeanServerParserModel
