import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic
import AiResponseParser.ValidMinutesDuration
import AiResponseParser.ValidFilePath
import AiResponseParser.Types
import AiResponseParser.KnownCodeLanguages.ToFence
import AiResponseParser.Types.ToFromStringCommon
import AiResponseParser.Types.ToStringDoc

namespace AiResponseParser

open NonEmpty.String
open NonEmpty.ListCorrectByConstruction
open KnownCodeLanguages

@[inline] instance : ToString ExecutableByServerCodeLang where
  toString := ExecutableByServerCodeLang.toFenceTag

@[inline] instance : ToString NonExecutableByServerCodeLang where
  toString := NonExecutableByServerCodeLang.toFenceTag

@[inline] instance : ToString KnownCodeLang where
  toString := KnownCodeLang.toFenceTag

@[inline] def MaybeLang.toSlice : MaybeLang → String.Slice
  | .known lang => lang.toFenceTag
  | .unknownOrEmpty str => if str.isEmpty then unknownLangStr else str

@[inline] instance : ToString MaybeLang where
  toString s := s.toSlice.copy

def JsonPath.toString (p : JsonPath) : String :=
  "$" ++ String.join (p.map fun
    | .key k => s!".{k.toString}"
    | .index i => s!"[{i}]")

@[inline] instance : ToString JsonPath where
  toString := JsonPath.toString

def UnsupportedToolReason.toString : UnsupportedToolReason → String
  | .unknownTool name => s!"unknown_tool({name.toString})"
  | .missingArgument arg => s!"missing_argument({arg.toString})"
  | .invalidArgument arg exp => s!"invalid_argument({arg.toString}, expected={exp.toString})"
  | .invalidFilePath raw => s!"invalid_file_path({raw.copy})"
  | .emptyCode => "empty_code"
  | .malformedArguments => "malformed_arguments"

instance : ToString UnsupportedToolReason where
  toString := UnsupportedToolReason.toString

-- ============================================================
-- Local formatting helpers
-- ============================================================

@[inline] private def formatLangSuffix (lang : MaybeLang) : String :=
  if isDefaultPlainLang lang then "" else s!", lang={lang}"

@[inline] private def formatTimeoutSuffix (timeout : ValidMinutesDuration) : String :=
  if timeout == ValidMinutesDuration.default1h then "" else s!", timeout={timeout}"

@[inline] private def formatExceptPath : Except String.Slice ValidFilePath → String
  | .ok p => p.toString
  | .error raw => if raw.isEmpty then "missing_path" else s!"invalid({raw.copy})"

@[inline] private def formatExceptTimeoutSuffix : Except ValidMinutesDuration String.Slice → String
  | .error t => formatTimeoutSuffix t
  | .ok raw => if raw.isEmpty then "" else s!", timeout=invalid({raw.copy})"

@[inline] private def formatAilibCall (fmt : BlockFormat) (name : String) (args : String := "") : String :=
  s!"{fmt.bullet} ailib.{name}({args})"

@[inline] private def formatAilibCallWithBody (fmt : BlockFormat) (name args body : String) : String :=
  appendPipeBody fmt.pipeIndent (formatAilibCall fmt name args) body

@[inline] private def formatErrorBlock (tag : String.Slice) (body : String := "") : String :=
  appendPipeBody defaultPipeIndent s!"! error({tag})" body

-- ============================================================
-- Pretty ToString formatting for golden `expected` files
-- ============================================================

private def formatCommand (fmt : BlockFormat) : Command → String
  | .execute lang code timeout =>
      appendPipeBody fmt.pipeIndent s!"{fmt.bullet} execute({lang}{formatTimeoutSuffix timeout})" code.toString
  | .write path code lang =>
      appendPipeBody fmt.pipeIndent s!"{fmt.bullet} write({path.toString}{formatLangSuffix lang})" code.toString
  | .cd path =>
      s!"{fmt.bullet} cd {path.toString}"
  | .delete path =>
      s!"{fmt.bullet} delete {path.toString}"

instance : ToString Command where
  toString := formatCommand topLevelBlockFormat

private def formatAilibCommand (fmt : BlockFormat) : AilibCommand → String
  | .showLines p fromL toL num =>
      formatAilibCall fmt "show_lines" s!"{p.toString}, {fromL}, {toL}, numbered={num}"
  | .showMatch p pat bef aft rx num =>
      formatAilibCall fmt "show_match" s!"{p.toString}, {pat}, before={bef}, after={aft}, regex={rx}, numbered={num}"
  | .findLines p pat rx =>
      formatAilibCall fmt "find_lines" s!"{p.toString}, {pat}, regex={rx}"
  | .findLine p pat rx uniq =>
      formatAilibCall fmt "find_line" s!"{p.toString}, {pat}, regex={rx}, unique={uniq}"
  | .replaceLines p fromL toL newTxt _ _ =>
      formatAilibCallWithBody fmt "replace_lines" s!"{p.toString}, {fromL}, {toL}" newTxt
  | .removeLines p fromL toL _ _ =>
      formatAilibCall fmt "remove_lines" s!"{p.toString}, {fromL}, {toL}"
  | .rm p =>
      formatAilibCall fmt "rm" (p.toString)
  | .replaceBetween p sA eA newTxt incl =>
      formatAilibCallWithBody fmt "replace_between" s!"{p.toString}, {repr sA}, {repr eA}, inclusive={incl}" newTxt
  | .replaceText p oldTxt newTxt cnt =>
      formatAilibCallWithBody fmt "replace_text" s!"{p.toString}, {repr oldTxt}, count={cnt}" newTxt
  | .ensureText p oldTxt newTxt cnt =>
      formatAilibCallWithBody fmt "ensure_text" s!"{p.toString}, {repr oldTxt}, count={cnt}" newTxt
  | .replaceRegex p pat repl cnt =>
      formatAilibCallWithBody fmt "replace_regex" s!"{p.toString}, {pat}, count={cnt}" repl
  | .insertBefore p anc txt =>
      formatAilibCallWithBody fmt "insert_before" s!"{p.toString}, {repr anc}" txt.toString
  | .insertAfter p anc txt =>
      formatAilibCallWithBody fmt "insert_after" s!"{p.toString}, {repr anc}" txt.toString
  | .writeNewFile p content skip =>
      formatAilibCallWithBody fmt "write_new_file" s!"{p.toString}, skip_if_exists={skip}" content
  | .run cmd timeoutSec tail chk strip quiet =>
      formatAilibCall fmt "run" s!"{repr cmd}, timeout={timeoutSec}, tail={tail}, check={chk}, strip_ansi={strip}, quiet={quiet}"
  | .git args tail chk rtk quiet =>
      formatAilibCall fmt "git" s!"{repr args}, tail={tail}, check={chk}, rtk={repr rtk}, quiet={quiet}"
  | .gitBranch =>
      formatAilibCall fmt "git_branch"
  | .gitRev ref =>
      formatAilibCall fmt "git_rev" ref.toString
  | .gitIsClean =>
      formatAilibCall fmt "git_is_clean"
  | .gitIsAncestor a d =>
      formatAilibCall fmt "git_is_ancestor" s!"{repr a}, {repr d}"
  | .rg args tail chk =>
      formatAilibCall fmt "rg" s!"{repr args}, tail={tail}, check={chk}"
  | .fd args tail chk =>
      formatAilibCall fmt "fd" s!"{repr args}, tail={tail}, check={chk}"
  | .gh args tail chk rtk jsonOut =>
      formatAilibCall fmt "gh" s!"{repr args}, tail={tail}, check={chk}, rtk={repr rtk}, json_out={jsonOut}"
  | .cargoTest pkgs extra =>
      formatAilibCall fmt "cargo_test" s!"packages={repr pkgs}, extra={repr extra}"
  | .cargoBuild rel pkgs extra =>
      formatAilibCall fmt "cargo_build" s!"release={rel}, packages={repr pkgs}, extra={repr extra}"
  | .cargoCheck pkgs extra =>
      formatAilibCall fmt "cargo_check" s!"packages={repr pkgs}, extra={repr extra}"
  | .cargoClippy pkgs extra =>
      formatAilibCall fmt "cargo_clippy" s!"packages={repr pkgs}, extra={repr extra}"
  | .rustfmtCheck paths =>
      formatAilibCall fmt "rustfmt_check" s!"{paths}"
  | .patchelfGui bin =>
      formatAilibCall fmt "patchelf_gui" (bin.toString)
  | .leanBeamEnsure root timeoutSec =>
      formatAilibCall fmt "lean_beam_ensure" s!"{root.toString}, timeout={timeoutSec}"
  | .leanBeamStop root =>
      formatAilibCall fmt "lean_beam_stop" (root.toString)
  | .leanBeam args root tail chk =>
      formatAilibCall fmt "lean_beam" s!"{repr args}, root={root.toString}, tail={tail}, check={chk}"
  | .leanLsp tool argsJson root timeoutSec =>
      formatAilibCall fmt "lean_lsp" s!"tool={repr tool}, args={repr argsJson}, root={root.toString}, timeout={timeoutSec}"
  | .groqChat prompt model maxTok =>
      formatAilibCall fmt "groq_chat" s!"{repr prompt}, model={repr model}, max_tokens={maxTok}"
  | .groqAgent task model cwd maxSteps cmdTimeout =>
      formatAilibCall fmt "groq_agent" s!"{repr task}, model={repr model}, cwd={repr cwd}, max_steps={maxSteps}, timeout={cmdTimeout}"

private def formatToolEntry : Except UnsupportedToolCommand ToolCommand → String
  | .ok (.core cmd) => formatCommand toolEntryBlockFormat cmd
  | .ok (.ailib cmd) => formatAilibCommand toolEntryBlockFormat cmd
  | .error err =>
      let nStr := if err.name.isEmpty then "" else s!", name={repr err.name.copy}"
      s!"  ! unsupported(path={err.path}{nStr}, reason={err.reason})"

private def formatSegment : Segment → String
  | .markdown text =>
      appendPipeBody defaultPipeIndent "- markdown" text.toString
  | .code lang code path =>
      let pathStr := match path with | some p => s!", path={p.toString}" | none => ""
      appendPipeBody defaultPipeIndent s!"- code({lang}{pathStr})" code.toString
  | .command cmd =>
      formatCommand topLevelBlockFormat cmd
  | .toolCalls cmds =>
      let lines := (cmds.head :: cmds.tail).map formatToolEntry
      "- tool_calls\n" ++ joinLines lines
  | .ignorePrev =>
      "- ignore_prev"

instance : ToString Segment where
  toString := formatSegment

private def formatUnterminatedXmlTagOfCommand : UnterminatedXmlTagOfCommand → String
  | .execute lang body timeout =>
      formatErrorBlock s!"unterminated_xml_tag_of_command(execute({lang}{formatExceptTimeoutSuffix timeout}))" body.copy
  | .write path body lang =>
      formatErrorBlock s!"unterminated_xml_tag_of_command(write({formatExceptPath path}{formatLangSuffix lang}))" body.copy
  | .cd path =>
      formatErrorBlock s!"unterminated_xml_tag_of_command(cd({formatExceptPath path}))"
  | .delete path =>
      formatErrorBlock s!"unterminated_xml_tag_of_command(delete({formatExceptPath path}))"

private def formatErroredSegment : ErroredSegment → String
  | .unterminatedFence fl body =>
      formatErrorBlock s!"unterminated_fence({fl})" body.copy
  | .unterminatedCodeBlock lang body =>
      formatErrorBlock s!"unterminated_code_block({lang})" body.copy
  | .unterminatedXmlTagOfCommand partialCmd =>
      formatUnterminatedXmlTagOfCommand partialCmd
  | .emptyCodeBlock lang =>
      formatErrorBlock s!"empty_code_block({lang})"
  | .emptyToolCalls =>
      formatErrorBlock "empty_tool_calls"
  | .invalidCommand reason raw =>
      formatErrorBlock s!"invalid_command({reason.toString})" raw.toString

instance : ToString ErroredSegment where
  toString := formatErroredSegment

def formatParseResult (res : ParseResult) : String :=
  if res.isEmpty then emptyInputStr
  else
    joinLines <| res.map fun
      | .ok seg => formatSegment seg
      | .error err => formatErroredSegment err

end AiResponseParser
