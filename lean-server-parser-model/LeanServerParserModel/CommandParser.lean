import ParseIt
import LeanServerParserModel.Types
import LeanServerParserModel.LexerTypes
import LeanServerParserModel.StringUtils
import LeanServerParserModel.MdExtractor
import LeanServerParserModel.JsonToolProviders
import LeanServerParserModel.ToolCallMapper
import LeanServerParserModel.Lexer
import LeanServerParserModel.TypesToString
import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic

namespace LeanServerParserModel

open ParseIt
open NonEmpty.String
open NonEmpty.ListCorrectByConstruction

-- ============================================================
-- ParseIt token parser setup
-- ============================================================

abbrev TokIter := Std.Iterators.Types.ArrayIterator ResponseToken
abbrev TokP (α : Type) := Parser Error.Trivial TokIter ResponseToken α

-- ============================================================
-- Language / timeout resolution helpers
-- ============================================================

def resolveCodeLanguage (raw : String) : CodeLanguage :=
  let low := toLowerAscii (trimStr raw)
  match ExecLang.ofString? low with
  | some el => .exec el
  | none =>
    match low with
    | "" => .unknown
    | "json" => .json
    | "md" | "markdown" => .markdown
    | "xml" => .xml
    | "html" => .html
    | "text" | "txt" | "plaintext" => .text
    | "tool_calls" | "toolcalls" => .toolCalls
    | _ =>
      match NonEmptyString.fromString? low with
      | some nes => .other nes
      | none => .unknown

def resolveExecLang (raw : String) (default : ExecLang := .python) : ExecLang :=
  let low := toLowerAscii (trimStr raw)
  if low.isEmpty then default
  else (ExecLang.ofString? low).getD default

def resolveTimeout (raw : String) : ValidMinutesDuration :=
  (ValidMinutesDuration.parse? raw).getD ValidMinutesDuration.default1h

-- ============================================================
-- Fold state for token → segment conversion
-- ============================================================

private inductive PendingState where
  | none
  | exec (timeout : ValidMinutesDuration)
  | write (path : ValidFilePath)

private structure FoldState where
  segmentsRev : Array (Except ErroredSegment Segment) := #[]
  pending : PendingState := .none
  proseAcc : Array String := #[]

private def nes? (s : String) : Option NonEmptyString :=
  NonEmptyString.fromString? s

private def pushSeg (st : FoldState) (seg : Except ErroredSegment Segment) : FoldState :=
  { st with segmentsRev := st.segmentsRev.push seg }

private def flushProse (st : FoldState) : FoldState :=
  if st.proseAcc.isEmpty then st
  else
    let text := "\n".intercalate st.proseAcc.toList
    match nes? text with
    | none => { st with proseAcc := #[] }
    | some nesVal =>
      { st with
        segmentsRev := st.segmentsRev.push (.ok (.markdown nesVal))
        proseAcc := #[] }

private def mkInvalidPathErr (raw : String) : Except ErroredSegment Segment :=
  let reason : NonEmptyString := ⟨"invalid_path", by decide⟩
  let rawNes : NonEmptyString := (nes? raw).getD ⟨"?", by decide⟩
  .error (.invalidCommand reason rawNes)

/-- Option C: tool_calls segments are always structured. -/
private def mkToolCallsSegment (codeTrimmed : String) : Except ErroredSegment Segment :=
  if codeTrimmed.isEmpty then
    .error .emptyToolCalls
  else if isEmptyToolCallJson codeTrimmed then
    .error .emptyToolCalls
  else
    match coerceCalls codeTrimmed with
    | some calls =>
      match toolCallsToEntries calls with
      | some nel => .ok (.toolCalls nel)
      | none => .error .emptyToolCalls
    | none =>
      let err : UnsupportedToolCommand := {
        path := []
        name := none
        reason := .malformedArguments }
      .ok (.toolCalls ⟨.inr err, []⟩)

-- ============================================================
-- Token processing (the core state machine)
-- ============================================================

private def processToken (st : FoldState) (tok : ResponseToken) : FoldState :=
  match tok with
  | .proseLine text =>
    let trimmed := trimStr text
    if trimmed.isEmpty then st
    else
      let st := flushProse st
      { st with proseAcc := st.proseAcc.push text }

  | .directive dir _raw =>
    let st := flushProse st
    match dir with
    | .cd p =>
      match ValidFilePath.fromString? p with
      | some vp => pushSeg { st with pending := .none } (.ok (.command (.cd vp)))
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .delete p =>
      match ValidFilePath.fromString? p with
      | some vp => pushSeg { st with pending := .none } (.ok (.command (.delete vp)))
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .write p =>
      match ValidFilePath.fromString? p with
      | some vp => { st with pending := .write vp }
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .execute timeout =>
      { st with pending := .exec (resolveTimeout timeout) }
    | .ignorePrev =>
      pushSeg { st with pending := .none } (.ok .ignorePrev)

  | .codeBlock _id source lang code closed _raw detectedPath =>
    let st := flushProse st
    let langResolved : CodeLanguage :=
      match resolveCodeLanguage lang with
      | .unknown => if (trimStr code).isEmpty then .unknown else .exec (detectExecLang code)
      | other => other
    if !closed then
      let err : ErroredSegment := match source with
        | .codeBlockTag => .unterminatedCodeBlock langResolved code
        | _ => .unterminatedFence langResolved code
      pushSeg { st with pending := .none } (.error err)
    else
      let codeTrimmed := trimStr code
      match st.pending with
      | .write path =>
        match nes? codeTrimmed with
        | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
        | some codeNes =>
          pushSeg { st with pending := .none } (.ok (.command (.write path codeNes langResolved)))
      | .exec timeout =>
        match nes? codeTrimmed with
        | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
        | some codeNes =>
          let execLang := resolveExecLang lang
          pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))
      | .none =>
        match source with
        | .toolCalls =>
          pushSeg st (mkToolCallsSegment codeTrimmed)
        | .codeBlockTag =>
          match nes? codeTrimmed with
          | none => pushSeg st (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            match detectedPath.bind ValidFilePath.fromString? with
            | some vp =>
              pushSeg st (.ok (.command (.write vp codeNes langResolved)))
            | none =>
              let execLang := resolveExecLang lang
              pushSeg st (.ok (.command (.execute execLang codeNes ValidMinutesDuration.default1h)))
        | .fenced =>
          if langResolved == .toolCalls then
            pushSeg st (mkToolCallsSegment codeTrimmed)
          else
            match nes? codeTrimmed with
            | none => pushSeg st (.error (.emptyCodeBlock langResolved))
            | some codeNes =>
              let dp := detectedPath.bind ValidFilePath.fromString?
              pushSeg st (.ok (.code langResolved codeNes dp))

  | .xmlCommand _id kind lang code timeout path closed _raw =>
    let st := flushProse st
    if !closed then
      let tagName : NonEmptyString := match kind with
        | .execute => ⟨"EXECUTE", by decide⟩
        | .write => ⟨"WRITE", by decide⟩
      pushSeg { st with pending := .none } (.error (.unterminatedXmlTag tagName code))
    else
      let codeTrimmed := trimStr code
      let langResolved : CodeLanguage :=
        match resolveCodeLanguage lang with
        | .unknown => if codeTrimmed.isEmpty then .unknown else .exec (detectExecLang code)
        | other => other
      match kind with
      | .execute =>
        match nes? codeTrimmed with
        | none => pushSeg st (.error (.emptyCodeBlock langResolved))
        | some codeNes =>
          let execLang := resolveExecLang lang
          let timeoutResolved := resolveTimeout timeout
          pushSeg st (.ok (.command (.execute execLang codeNes timeoutResolved)))
      | .write =>
        match ValidFilePath.fromString? path with
        | none => pushSeg st (mkInvalidPathErr path)
        | some vp =>
          match nes? codeTrimmed with
          | none => pushSeg st (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            pushSeg st (.ok (.command (.write vp codeNes langResolved)))

-- ============================================================
-- ParseIt-based parser over token array
-- ============================================================

private def allTokensParser : TokP FoldState :=
  foldl processToken {} anyToken

def parseTokensToResult (tokens : Array ResponseToken) : ParseResult :=
  match allTokensParser.parseArray tokens with
  | .ok finalSt =>
    let finalSt := flushProse finalSt
    finalSt.segmentsRev.toList
  | .error _ => []

def parseResponse (input : String) : ParseResult :=
  if (trimStr input).isEmpty then []
  else
    let tokens := scanResponseTokens input
    parseTokensToResult tokens.toArray

-- ============================================================
-- Downstream helpers
-- ============================================================

def applyIgnorePrev (result : ParseResult) : ParseResult :=
  let rec go (acc : Array (Except ErroredSegment Segment)) (remaining : List (Except ErroredSegment Segment)) : Array (Except ErroredSegment Segment) :=
    match remaining with
    | [] => acc
    | (.ok .ignorePrev) :: rest =>
      -- Remove the most recent command/toolCalls segment from acc
      let acc' :=
        match acc.back? with
        | some (.ok (.command _)) | some (.ok (.toolCalls _)) => acc.pop
        | _ => acc
      go acc' rest
    | seg :: rest => go (acc.push seg) rest
  (go #[] result).toList

def toExplicitCommands (result : ParseResult) : List Command :=
  result.filterMap fun
    | .ok (.command cmd) => some cmd
    | _ => none

def toManualCommands (result : ParseResult) : List Command :=
  toExplicitCommands result

def toAutoExecCommands (result : ParseResult) : List Command :=
  let explicit := toExplicitCommands result
  if !explicit.isEmpty then explicit
  else
    -- Check for single python code block with `import ailib`
    let codeBlocks := result.filterMap fun
      | .ok (.code (.exec .python) code _) => some code
      | _ => none
    match codeBlocks with
    | [code] =>
      if containsWord code.toString "ailib" then
        let cmd : Command := .execute .python code ValidMinutesDuration.default1h
        [cmd]
      else []
    | _ => []

def toFileBlocks (result : ParseResult) : List FileBlock :=
  let rec go (idx : Nat) (acc : List FileBlock) : List (Except ErroredSegment Segment) → List FileBlock
    | [] => acc.reverse
    | seg :: rest =>
      match seg with
      | .ok (.command (.write path code lang)) =>
        go (idx + 1) ({ index := idx, path := path, content := code, language := lang } :: acc) rest
      | .ok (.code lang code (some path)) =>
        go (idx + 1) ({ index := idx, path := path, content := code, language := lang } :: acc) rest
      | _ => go idx acc rest
  go 0 [] result

-- ============================================================
-- Turn-based parsing (for chat UI flow)
-- ============================================================

structure ExtractedCodeBlock where
  language : String
  code : String
  deriving Repr, BEq

structure ExtractedTurn where
  chatContent : String := ""
  codeBlocks : List ExtractedCodeBlock := []
  deriving Repr, BEq

def parseCommandsFromTurn (turn : ExtractedTurn) : ParseResult :=
  let chatResult := parseResponse turn.chatContent
  if turn.codeBlocks.isEmpty then chatResult
  else
    -- Append code blocks as segments
    let blockSegments : List (Except ErroredSegment Segment) := turn.codeBlocks.filterMap fun cb =>
      let langResolved := resolveCodeLanguage cb.language
      let codeTrimmed := trimStr cb.code
      match nes? codeTrimmed with
      | none => none
      | some codeNes => some (.ok (.code langResolved codeNes none))
    chatResult ++ blockSegments

end LeanServerParserModel
