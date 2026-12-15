import LeanServerParserModel.Types
import LeanServerParserModel.StringUtils
import LeanServerParserModel.MdExtractor
import LeanServerParserModel.JsonScan
import LeanServerParserModel.ToolCallMapper
import LeanServerParserModel.Lexer

namespace LeanServerParserModel

private def defaultCommandTimeout : String := "1h"

def normalizeSupportedLanguage (raw : String) : Option ExecLang :=
  match toLowerAscii (trimStr raw) with
  | "python" | "py" | "python3" => some .python
  | "bash" | "sh" | "shell" | "zsh" => some .bash
  | "bun" | "ts" | "typescript" | "js" | "javascript" => some .bun
  | "node" | "nodejs" => some .node
  | _ => none

structure CommandParseOptions where
  allowEmptyLangExecute : Bool := true
  defaultEmptyLang : ExecLang := .python
  deriving Repr, BEq

structure ExtractedCodeBlock where
  language : String
  code : String
  deriving Repr, BEq

structure ExtractedTurn where
  chatContent : String := ""
  codeBlocks : List ExtractedCodeBlock := []
  deriving Repr, BEq

private def resolveExecLang (fenceLang : String) (opts : CommandParseOptions := {}) : Option ExecLang :=
  let trimmed := toLowerAscii (trimStr fenceLang)
  if trimmed.isEmpty then
    if !opts.allowEmptyLangExecute then none
    else some opts.defaultEmptyLang
  else match normalizeSupportedLanguage trimmed with
  | some l => some l
  | none => some .python

private inductive PendingState where
  | none
  | exec (timeout : String)
  | write (path : String)

private structure FoldState where
  commandsRev : List ParsedCommand := []
  pending : PendingState := .none
  unterminatedFenceLang : Option String := none

private def foldToken (opts : CommandParseOptions) (st : FoldState) (tok : ResponseToken) : FoldState :=
  match tok with
  | .proseLine text =>
    if (trimStr text).isEmpty then st
    else { st with pending := .none }
  | .directive dir _ =>
    match dir with
    | .cd p =>
      let cmd : ParsedCommand := { lang := .cd, timeout := "10s", code := p, rawTrigger := "CD", path := "" }
      { st with pending := .none, commandsRev := cmd :: st.commandsRev }
    | .delete p =>
      let cmd : ParsedCommand := { lang := .deleteFile, timeout := "10s", code := "", rawTrigger := "DELETE", path := p }
      { st with pending := .none, commandsRev := cmd :: st.commandsRev }
    | .write p =>
      { st with pending := .write p }
    | .execute timeout =>
      { st with pending := .exec timeout }
    | .ignorePrev =>
      match st.pending with
      | .write _ => { st with pending := .none }
      | _ =>
        match st.commandsRev with
        | _ :: rest => { st with commandsRev := rest }
        | [] => st
  | .codeBlock _ _ lang code closed _ _ =>
    if !closed then
      { st with pending := .none, unterminatedFenceLang := some lang }
    else
      let trimmedCode := trimStr code
      match st.pending with
      | .write p =>
        let cmd : ParsedCommand := { lang := .writeFile, timeout := "10s", code := trimmedCode, rawTrigger := "WRITE", path := p }
        { st with pending := .none, commandsRev := cmd :: st.commandsRev }
      | .exec timeout =>
        if trimmedCode.isEmpty then { st with pending := .none }
        else match resolveExecLang lang opts with
          | some elang =>
            let cmd : ParsedCommand := { lang := elang.toCmdLang, timeout := timeout, code := trimmedCode, rawTrigger := "EXECUTE", path := "" }
            { st with pending := .none, commandsRev := cmd :: st.commandsRev }
          | none => { st with pending := .none }
      | .none => st
  | .xmlCommand _ kind lang code timeout path _ =>
    match kind with
    | .write =>
      let cmd : ParsedCommand := { lang := .writeFile, timeout := "10s", code := code, rawTrigger := "WRITE", path := path }
      { st with pending := .none, commandsRev := cmd :: st.commandsRev }
    | .execute =>
      if code.isEmpty then { st with pending := .none }
      else match resolveExecLang lang opts with
        | some elang =>
          let cmd : ParsedCommand := { lang := elang.toCmdLang, timeout := timeout, code := code, rawTrigger := "EXECUTE", path := "" }
          { st with pending := .none, commandsRev := cmd :: st.commandsRev }
        | none => { st with pending := .none }

def parseCommandsFromTokens (tokens : List ResponseToken) (opts : CommandParseOptions := {}) : CommandParseResult :=
  let finalSt := tokens.foldl (foldToken opts) {}
  let cmds := finalSt.commandsRev.reverse
  match finalSt.unterminatedFenceLang with
  | some fl => .error (.unterminatedFence fl cmds)
  | none => .ok cmds

def parseCommands (text : String) (opts : CommandParseOptions := {}) : CommandParseResult :=
  if (trimStr text).isEmpty then .error .emptyInput
  else parseCommandsFromTokens (scanResponseTokens text) opts

private def collectCommands : CommandParseResult → List ParsedCommand
  | .ok cmds => cmds
  | .error (.unterminatedFence _ partialCmds) => partialCmds
  | .error .emptyInput => []

def extractBlockCommands (language code : String) : List ParsedCommand :=
  let trimmed := trimStr code
  if trimmed.isEmpty then []
  else
    let norm := toLowerAscii (trimStr language)
    if norm == "tool_calls" || norm == "tool_call" || norm == "toolcalls" then
      match coerceCalls trimmed with
      | some calls => toolCallsToCommands calls
      | none => []
    else
      let execLang? :=
        match normalizeSupportedLanguage language with
        | some l => some l
        | none => if norm.isEmpty then some .python else none
      match execLang? with
      | some elang =>
        [{ lang := elang.toCmdLang, timeout := defaultCommandTimeout, code := trimmed, rawTrigger := "EXECUTE", path := "" }]
      | none =>
        if norm == "json" || norm.isEmpty then
          match coerceCalls trimmed with
          | some calls => toolCallsToCommands calls
          | none => []
        else []

def extractTurnScriptBlocksFromTokens (tokens : List ResponseToken) : List TurnScriptBlock :=
  tokens.filterMap fun tok =>
    match tok with
    | .codeBlock _ _ lang code closed _ _ =>
      if closed && !(trimStr code).isEmpty then
        let trimmed := trimStr code
        let cmds := extractBlockCommands lang trimmed
        if cmds.isEmpty then none
        else some { language := lang, code := trimmed, commands := cmds }
      else none
    | _ => none

structure TurnCommandSummary where
  explicitResult : CommandParseResult
  scriptBlocks : List TurnScriptBlock
  manualCommands : List ParsedCommand
  autoExecResult : CommandParseResult
  deriving Repr, BEq

def summarizeTurnCommandsFromTokens (chat : String) (tokens : List ResponseToken) : TurnCommandSummary :=
  let markdownResult :=
    if tokens.isEmpty then .error .emptyInput
    else parseCommandsFromTokens tokens
  let explicitResult :=
    if !(collectCommands markdownResult).isEmpty then markdownResult
    else
      let tcCmds := parseToolCallCommandsFromTurn chat tokens
      if !tcCmds.isEmpty then .ok tcCmds
      else markdownResult
  let explicitCmds := collectCommands explicitResult
  let scriptBlocks := extractTurnScriptBlocksFromTokens tokens
  let manualCommands :=
    if !explicitCmds.isEmpty then explicitCmds
    else scriptBlocks.foldl (fun acc b => acc ++ b.commands) []
  let autoExecResult :=
    if explicitCmds.isEmpty then
      match scriptBlocks with
      | [only] =>
        if normalizeSupportedLanguage only.language == some .python && containsWord only.code "ailib" then
          .ok only.commands
        else explicitResult
      | _ => explicitResult
    else explicitResult
  { explicitResult, scriptBlocks, manualCommands, autoExecResult }

def summarizeTurnCommands (chat : String) : TurnCommandSummary :=
  let tokens := if (trimStr chat).isEmpty then [] else scanResponseTokens chat
  summarizeTurnCommandsFromTokens chat tokens

def parseResponseToGolden (input : String) : GoldenOutput :=
  let tokens := if (trimStr input).isEmpty then [] else scanResponseTokens input "seg"
  let summary := summarizeTurnCommandsFromTokens input tokens
  let files := parseMarkdownFilesFromTokens tokens
  let segments := tokensToResponseSegments tokens
  {
    explicit := summary.explicitResult
    manual := summary.manualCommands
    autoExec := summary.autoExecResult
    files := files
    segments := segments
  }


private def cleanExtractedCode (code : String) : String :=
  let lines := splitLines (normalizeNewlines code)
  let lines1 := match lines with
    | first :: rest => if (trimStr first).startsWith "```" then rest else lines
    | [] => []
  let lines2 := match lines1.reverse with
    | last :: restRev => if trimStr last == "```" then restRev.reverse else lines1
    | [] => []
  trimStr (joinWith "\n" lines2)

def parseCommandsFromTurn (turn : ExtractedTurn) (opts : CommandParseOptions := {}) : CommandParseResult :=
  let tokens := if (trimStr turn.chatContent).isEmpty then [] else scanResponseTokens turn.chatContent
  let direct := if tokens.isEmpty then .error .emptyInput else parseCommandsFromTokens tokens opts
  if !(collectCommands direct).isEmpty then direct
  else if !turn.codeBlocks.isEmpty then
    let execTriggers := tokens.filterMap fun tok =>
      match tok with
      | .directive (.execute t) _ => some (if t.isEmpty then defaultCommandTimeout else t)
      | _ => none
    if !execTriggers.isEmpty && execTriggers.length == turn.codeBlocks.length then
      let paired := (execTriggers.zip turn.codeBlocks).filterMap fun (timeout, cb) =>
        let code := cleanExtractedCode cb.code
        if code.isEmpty then none
        else (resolveExecLang cb.language opts).map fun elang =>
          { lang := elang.toCmdLang, timeout := timeout, code := code, rawTrigger := "EXECUTE", path := "" }
      if !paired.isEmpty then .ok paired
      else .ok []
    else
      let syn := ((List.range turn.codeBlocks.length).zip turn.codeBlocks).map fun (idx, cb) =>
        ResponseToken.codeBlock s!"syn_{idx}" .fenced (toLowerAscii (trimStr cb.language)) (cleanExtractedCode cb.code) true cb.code none
      let mdRes := parseCommandsFromTokens (tokens ++ syn) opts
      if !(collectCommands mdRes).isEmpty then mdRes
      else
        let tc := parseToolCallCommandsFromTurn turn.chatContent tokens
        if !tc.isEmpty then .ok tc else mdRes
  else
    let tc := parseToolCallCommandsFromTurn turn.chatContent tokens
    if !tc.isEmpty then .ok tc else direct

end LeanServerParserModel
