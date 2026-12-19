module

public import AiResponseParser.KnownCodeLanguages.ToFence
public import AiResponseParser.Types.ToStringDoc

@[expose] public section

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


@[inline] def quoteStr (s : String) : String := s!"{repr s}"

@[inline] def formatLangSuffix (lang : MaybeLang) : String :=
  if isDefaultPlainLang lang then "" else s!", lang={lang}"

@[inline] def formatTimeoutSuffix (timeout defaultTimeout : ValidMinutesDuration) : String :=
  if timeout == defaultTimeout then "" else s!", timeout={timeout}"

@[inline] def formatExceptPath : Except String.Slice ValidFilePath → String
  | .ok p => quoteStr p.toString
  | .error raw => if raw.isEmpty then "missing_path" else s!"invalid({raw.copy})"

@[inline] def formatExceptTimeoutSuffix (x : Except ValidMinutesDuration String.Slice)
    (defaultTimeout : ValidMinutesDuration) : String :=
  match x with
  | .error t => formatTimeoutSuffix t defaultTimeout
  | .ok raw => if raw.isEmpty then "" else s!", timeout=invalid({raw.copy})"

@[inline] def formatAilibCall (fmt : BlockFormat) (name : String) (args : String := "") : String :=
  s!"{fmt.bullet} ailib.{name}({args})"

@[inline] def formatAilibCallWithBody (fmt : BlockFormat) (name args body : String) : String :=
  appendPipeBody fmt.pipeIndent (formatAilibCall fmt name args) body

def formatAilibCallWithLabeledBodies (fmt : BlockFormat) (name args : String)
    (bodies : List (String × String)) : String := Id.run do
  let mut out := formatAilibCall fmt name args
  for (label, body) in bodies do
    out := out ++ s!"\n{indentSpaces fmt.pipeIndent}- {label}"
    if !body.isEmpty then
      out := out ++ "\n" ++ indentPipeBlock fmt.pipeIndent body.toSlice
  return out

@[inline] def formatErrorBlock (tag : String.Slice) (body : String := "") : String :=
  appendPipeBody defaultPipeIndent s!"! error({tag})" body


-- ============================================================
-- Pretty ToString formatting for golden `expected` files
-- ============================================================

def formatCommand (fmt : BlockFormat) (cmd : Command) (defaultTimeout : ValidMinutesDuration) : String :=
  match cmd with
  | .execute lang code timeout =>
      appendPipeBody fmt.pipeIndent s!"{fmt.bullet} execute({lang}{formatTimeoutSuffix timeout defaultTimeout})" code.toString
  | .write path code lang =>
      appendPipeBody fmt.pipeIndent s!"{fmt.bullet} write({repr path.toString}{formatLangSuffix lang})" code.toString
  | .cd path =>
      s!"{fmt.bullet} cd {repr path.toString}"
  | .delete path =>
      s!"{fmt.bullet} delete {repr path.toString}"

def formatAilibCommand (fmt : BlockFormat) (cmd : AilibCommand)
    (perChatTimeoutMin : ValidMinutesDuration) : String :=
  match cmd with
  | .showLines p fromL toL num =>
      formatAilibCall fmt "show_lines" s!"{repr p.toString}, {fromL}, {toL}, numbered={num}"
  | .showMatch p pat bef aft rx num =>
      formatAilibCall fmt "show_match" s!"{repr p.toString}, {repr pat.toString}, before={bef}, after={aft}, regex={rx}, numbered={num}"
  | .findLines p pat rx =>
      formatAilibCall fmt "find_lines" s!"{repr p.toString}, {repr pat.toString}, regex={rx}"
  | .findLine p pat rx uniq =>
      formatAilibCall fmt "find_line" s!"{repr p.toString}, {repr pat.toString}, regex={rx}, unique={uniq}"
  | .replaceLines p fromL toL newTxt _ _ =>
      formatAilibCallWithBody fmt "replace_lines" s!"{repr p.toString}, {fromL}, {toL}" newTxt
  | .removeLines p fromL toL _ _ =>
      formatAilibCall fmt "remove_lines" s!"{repr p.toString}, {fromL}, {toL}"
  | .rm p =>
      formatAilibCall fmt "rm" (quoteStr p.toString)
  | .replaceBetween p sA eA newTxt incl =>
      formatAilibCallWithLabeledBodies fmt "replace_between" s!"{repr p.toString}, inclusive={incl}"
        [("before", s!"start_anchor: {sA}\nend_anchor: {eA}"), ("after", newTxt)]
  | .replaceText p oldTxt newTxt cnt =>
      formatAilibCallWithLabeledBodies fmt "replace_text" s!"{repr p.toString}, count={cnt}"
        [("before", oldTxt.toString), ("after", newTxt)]
  | .ensureText p oldTxt newTxt cnt =>
      formatAilibCallWithLabeledBodies fmt "ensure_text" s!"{repr p.toString}, count={cnt}"
        [("before", oldTxt.toString), ("after", newTxt)]
  | .replaceRegex p pat repl cnt =>
      formatAilibCallWithLabeledBodies fmt "replace_regex" s!"{repr p.toString}, count={cnt}"
        [("before", pat.toString), ("after", repl)]
  | .insertBefore p anc txt =>
      formatAilibCallWithBody fmt "insert_before" s!"{repr p.toString}, {repr anc.toString}" txt.toString
  | .insertAfter p anc txt =>
      formatAilibCallWithBody fmt "insert_after" s!"{repr p.toString}, {repr anc.toString}" txt.toString
  | .writeNewFile p content skip =>
      formatAilibCallWithBody fmt "write_new_file" s!"{repr p.toString}, skip_if_exists={skip}" content
  | .run cmd timeout tail chk strip quiet =>
      let timeoutStr := if timeout == perChatTimeoutMin then "" else s!", timeout={timeout}"
      formatAilibCall fmt "run" s!"{repr cmd.toString}{timeoutStr}, tail={tail}, check={chk}, strip_ansi={strip}, quiet={quiet}"
  | .git args tail chk rtk quiet =>
      formatAilibCall fmt "git" s!"{repr args}, tail={tail}, check={chk}, rtk={repr rtk}, quiet={quiet}"
  | .gitBranch =>
      formatAilibCall fmt "git_branch"
  | .gitRev ref =>
      formatAilibCall fmt "git_rev" (quoteStr ref.toString)
  | .gitIsClean =>
      formatAilibCall fmt "git_is_clean"
  | .gitIsAncestor a d =>
      formatAilibCall fmt "git_is_ancestor" s!"{repr a.toString}, {repr d.toString}"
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
      formatAilibCall fmt "rustfmt_check" s!"{repr (paths.map fun x => x.toString)}"
  | .patchelfGui bin =>
      formatAilibCall fmt "patchelf_gui" (quoteStr bin.toString)
  | .leanBeamEnsure root timeoutSec =>
      formatAilibCall fmt "lean_beam_ensure" s!"{repr root.toString}, timeout={timeoutSec}"
  | .leanBeamStop root =>
      formatAilibCall fmt "lean_beam_stop" (quoteStr root.toString)
  | .leanBeam args root tail chk =>
      formatAilibCall fmt "lean_beam" s!"{repr args}, root={repr root.toString}, tail={tail}, check={chk}"
  | .leanLsp tool argsJson root timeoutSec =>
      formatAilibCall fmt "lean_lsp" s!"tool={repr (tool.map fun x => x.toString)}, args={repr argsJson}, root={repr root.toString}, timeout={timeoutSec}"
  | .groqChat prompt model maxTok =>
      formatAilibCall fmt "groq_chat" s!"{repr prompt.toString}, model={repr (model.map fun x => x.toString)}, max_tokens={maxTok}"
  | .groqAgent task model cwd maxSteps cmdTimeout =>
      formatAilibCall fmt "groq_agent" s!"{repr task.toString}, model={repr (model.map fun x => x.toString)}, cwd={repr (cwd.map fun x => x.toString)}, max_steps={maxSteps}, timeout={cmdTimeout}"

def formatToolEntry (defaultTimeout : ValidMinutesDuration) : Except UnsupportedToolCommand ToolCommand → String
  | .ok (.core cmd) => formatCommand toolEntryBlockFormat cmd defaultTimeout
  | .ok (.ailib cmd) => formatAilibCommand toolEntryBlockFormat cmd defaultTimeout
  | .error err =>
      let nStr := if err.name.isEmpty then "" else s!", name={repr err.name.copy}"
      s!"  ! unsupported(path={err.path}{nStr}, reason={err.reason})"

def formatToolEntriesLines (defaultTimeout : ValidMinutesDuration)
    (cmds : NonEmptyList (Except UnsupportedToolCommand ToolCommand)) : String :=
  let lines := (cmds.head :: cmds.tail).map fun entry =>
    (formatToolEntry defaultTimeout entry).trimAsciiStart.copy
  joinLines lines

def formatSegment (defaultTimeout : ValidMinutesDuration) : Segment → String
  | .markdown text =>
      appendPipeBody defaultPipeIndent "- markdown" text.toString
  | .code lang code path =>
      let pathStr := match path with | some p => s!", path={repr p.toString}" | none => ""
      appendPipeBody defaultPipeIndent s!"- code({lang}{pathStr})" code.toString
  | .command cmd =>
      formatCommand topLevelBlockFormat cmd defaultTimeout
  | .toolCalls cmds =>
      let lines := (cmds.head :: cmds.tail).map (formatToolEntry defaultTimeout)
      "- tool_calls\n" ++ joinLines lines
  | .ignorePrev =>
      "- ignore_prev"

def formatUnterminatedXmlTagOfCommand (defaultTimeout : ValidMinutesDuration) : UnterminatedXmlTagOfCommand → String
  | .execute lang body timeout =>
      formatErrorBlock s!"unterminated_xml_tag_of_execute_command({lang}{formatExceptTimeoutSuffix timeout defaultTimeout})" body.copy
  | .write path body lang =>
      formatErrorBlock s!"unterminated_xml_tag_of_write_command({formatExceptPath path}{formatLangSuffix lang})" body.copy
  | .cd path =>
      formatErrorBlock s!"unterminated_xml_tag_of_cd_command({formatExceptPath path})"
  | .delete path =>
      formatErrorBlock s!"unterminated_xml_tag_of_delete_command({formatExceptPath path})"

def formatErroredSegment (defaultTimeout : ValidMinutesDuration) : ErroredSegment → String
  | .unterminatedFence fl body =>
      formatErrorBlock s!"unterminated_fence({fl})" body.copy
  | .unterminatedCodeBlock lang body =>
      formatErrorBlock s!"unterminated_code_block({lang})" body.copy
  | .unterminatedXmlTagOfCommand partialCmd =>
      formatUnterminatedXmlTagOfCommand defaultTimeout partialCmd
  | .emptyCodeBlock lang =>
      formatErrorBlock s!"empty_code_block({lang})"
  | .emptyToolCalls =>
      formatErrorBlock "empty_tool_calls"
  | .invalidCommand reason raw =>
      formatErrorBlock s!"invalid_command({reason.toString})" raw.toString

def formatParseResult (defaultTimeout : ValidMinutesDuration) (res : ParseResult) : String :=
  if res.isEmpty then emptyInputStr
  else
    joinLines <| res.map fun
      | .ok seg => formatSegment defaultTimeout seg
      | .error err => formatErroredSegment defaultTimeout err

end AiResponseParser
