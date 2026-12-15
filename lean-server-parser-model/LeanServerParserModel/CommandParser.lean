import ParseIt
import Lean.Data.Json
import LeanServerParserModel.Types
import LeanServerParserModel.Lexer.Types
import LeanServerParserModel.StringUtils
import LeanServerParserModel.LangDetect
import LeanServerParserModel.MdExtractor
import LeanServerParserModel.MultilineCodeBlocks
import LeanServerParserModel.JsonToolProviders
import LeanServerParserModel.ToolCallMapper
import LeanServerParserModel.Lexer
import LeanServerParserModel.TypesToString
import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic

namespace LeanServerParserModel

open Lean
open ParseIt
open NonEmpty.String
open NonEmpty.ListCorrectByConstruction
open LeanServerParserModel.Lexer
open LeanServerParserModel.KnownCodeLanguages

-- ============================================================
-- Language / timeout / attribute helpers
-- ============================================================

def resolveMaybeExecLang (raw : String) : MaybeExecLang :=
  MaybeExecLang.ofString raw

def resolveExecLang (raw : String) (default : ExecLang := .python) : ExecLang :=
  let low := toLowerAscii (trimStr raw)
  if low.isEmpty then default
  else (ExecLang.ofString? low).getD default

def resolveTimeout (raw : String) : ValidMinutesDuration :=
  (ValidMinutesDuration.parse? raw).getD ValidMinutesDuration.default1h

private def findAttr (attrs : List TagAttr) (keys : List String) : Option String :=
  attrs.findSome? fun a =>
    match a.key? with
    | some k => if keys.contains k then some a.value else none
    | none => none

private def findBareAttr (attrs : List TagAttr) : Option String :=
  attrs.findSome? fun a => if a.key?.isNone then some a.value else none

private def stripEdgeNewlines (s : String) : String :=
  let s1 := if s.startsWith "\n" then (s.drop 1).toString else s
  if s1.endsWith "\n" then (s1.dropEnd 1).toString else s1

private def xmlInvokesToCalls (invokes : List XmlToolInvoke) : List ExtractedToolCall :=
  invokes.mapIdx fun idx inv =>
    let argsJson : Json :=
      match inv.rawArgsJson? with
      | some rawJson =>
        match parseJsonLenient rawJson with
        | some j => if isJsonObj j then j else Json.mkObj []
        | none => Json.mkObj []
      | none =>
        let pairs := inv.params.map fun p =>
          let rawVal := stripEdgeNewlines p.value
          let jv : Json :=
            match parseJsonSafe (trimStr rawVal) with
            | some (.obj o) => .obj o
            | some (.arr a) => .arr a
            | _ => .str rawVal
          (p.name, jv)
        Json.mkObj pairs
    { name := inv.name
      args := argsJson
      basePath := [.index idx] }

-- ============================================================
-- Fold state for Lexer.ResponseToken -> ParseResult
-- ============================================================

private inductive PendingState where
  | none
  | exec (timeout : ValidMinutesDuration)
  | write (path : ValidFilePath)
  deriving BEq

private structure FoldState where
  segmentsRev : Array (Except ErroredSegment Segment) := #[]
  pending : PendingState := .none
  abandonedWritePath : Option ValidFilePath := none
  proseAcc : String := ""

private def nes? (s : String) : Option NonEmptyString :=
  NonEmptyString.fromString? s

private def pushSeg (st : FoldState) (seg : Except ErroredSegment Segment) : FoldState :=
  { st with segmentsRev := st.segmentsRev.push seg }

private def flushProse (st : FoldState) : FoldState :=
  let trimmed := trimStr st.proseAcc
  match nes? trimmed with
  | none => { st with proseAcc := "" }
  | some nesVal =>
    { st with
      segmentsRev := st.segmentsRev.push (.ok (.markdown nesVal))
      proseAcc := "" }

private def appendProse (st : FoldState) (txt : String) : FoldState :=
  let cleared := if (trimStr txt).isEmpty then st.abandonedWritePath else none
  { st with proseAcc := st.proseAcc ++ txt, abandonedWritePath := cleared }

private def mkInvalidPathErr (raw : String) : Except ErroredSegment Segment :=
  let reason : NonEmptyString := ⟨"invalid_path", by decide⟩
  let rawNes : NonEmptyString := (nes? raw).getD ⟨"?", by decide⟩
  .error (.invalidCommand reason rawNes)

private def mkToolCallsSegment (codeTrimmed : String) : Except ErroredSegment Segment :=
  if codeTrimmed.isEmpty || isEmptyToolCallJson codeTrimmed then
    .error .emptyToolCalls
  else
    match coerceCalls codeTrimmed with
    | some calls =>
      match toolCallsToEntries calls with
      | some nel => .ok (.toolCalls nel)
      | none => .error .emptyToolCalls
    | none =>
      let err : UnsupportedToolCommand := { path := [], name := none, reason := .malformedArguments }
      .ok (.toolCalls ⟨.inr err, []⟩)

private def extractXmlPayloadFromBody (body : XmlBody) : Option String × String :=
  match body with
  | .raw text => (none, text)
  | .fenced info code => (info.langToken?, code)

private def resolveXmlExecLang (attrs : List TagAttr) (innerLang? : Option String)
    (outerLang? : Option String) (code : String) : MaybeExecLang :=
  let explicit? := firstSomeOpt [
    findAttr attrs ["language", "lang"],
    findBareAttr attrs
  ]
  match explicit? with
  | some l => resolveMaybeExecLang l
  | none =>
    match innerLang? with
    | some l =>
      match resolveMaybeExecLang l with
      | .inr "" => .inl (detectExecLang code)
      | other => other
    | none =>
      match outerLang? with
      | some l =>
        match resolveMaybeExecLang l with
        | .inr "" => .inl (detectExecLang code)
        | other => other
      | none => .inl (detectExecLang code)

private def processXmlExecute (st : FoldState) (attrs : List TagAttr) (body : XmlBody)
    (term : XmlTermination) (outerLang? : Option String := none) : FoldState :=
  let (innerLang?, codeRaw) := extractXmlPayloadFromBody body
  let codeTrimmed := trimStr codeRaw
  let langResolved := resolveXmlExecLang attrs innerLang? outerLang? codeTrimmed
  match term with
  | .interrupted | .eof =>
    pushSeg { st with pending := .none } (.error (.unterminatedXmlTagOfExecuteCommand langResolved codeTrimmed))
  | .closed =>
    match nes? codeTrimmed with
    | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
    | some codeNes =>
      let execLang := match langResolved with | .inl el => el | .inr _ => detectExecLang codeTrimmed
      let timeout := match findAttr attrs ["timeout"] with
        | some t => resolveTimeout t
        | none => ValidMinutesDuration.default1h
      pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))

private def processToken (st : FoldState) (tok : Lexer.ResponseToken) : FoldState :=
  match tok with
  | .prose text _ =>
    appendProse st text

  | .directive dir _ _ =>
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
    | .execute timeout? =>
      { st with pending := .exec (resolveTimeout (timeout?.getD "1h")) }
    | .ignorePrev =>
      let abandoned := match st.pending with | .write vp => some vp | _ => none
      pushSeg { st with pending := .none, abandonedWritePath := abandoned } (.ok .ignorePrev)

  | .fence info body closed _ _ =>
    let st := flushProse st
    let langTag := info.langToken?.getD ""
    let langResolved := resolveMaybeExecLang langTag
    if !closed then
      let errLang := if langResolved == .inr "" && !(trimStr body).isEmpty then .inl (detectExecLang body) else langResolved
      pushSeg { st with pending := .none } (.error (.unterminatedFence errLang body))
    else
      let isDoc := (info.knownLang?.map (·.lexSpec.isDocFence)).getD false
      -- Check for embedded `<EXECUTE>` / `<escape><EXECUTE>` inside non-doc fences
      match (if !isDoc && st.pending == .none then parseEmbeddedXmlCommand? body else none) with
      | some (.xmlBlock (.execute attrs) xBody term _ _) =>
        processXmlExecute st attrs xBody term info.langToken?
      | _ =>
        let codeTrimmed := trimStr body
        match st.pending with
        | .write path =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            let finalLang := if langResolved == .inr "" then .inr "text" else langResolved
            pushSeg { st with pending := .none } (.ok (.command (.write path codeNes finalLang)))
        | .exec timeout =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            let execLang := match langResolved with | .inl el => el | .inr _ => detectExecLang codeTrimmed
            pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))
        | .none =>
          if langResolved == .inr "tool_calls" then
            pushSeg st (mkToolCallsSegment codeTrimmed)
          else
            match nes? codeTrimmed with
            | none => pushSeg st (.error (.emptyCodeBlock langResolved))
            | some codeNes =>
              -- Keep untagged fences as `.inr ""` until post-processing!
              pushSeg { st with abandonedWritePath := none } (.ok (.code langResolved codeNes st.abandonedWritePath))

  | .xmlBlock kind body term _ _ =>
    let st := flushProse st
    match kind with
    | .execute attrs =>
      processXmlExecute st attrs body term none
    | .write path =>
      let (innerLang?, codeRaw) := extractXmlPayloadFromBody body
      let codeTrimmed := trimStr codeRaw
      let langResolved := match innerLang? with
        | some l => resolveMaybeExecLang l
        | none => .inr "text"
      match term with
      | .interrupted | .eof =>
        pushSeg { st with pending := .none } (.error (.unterminatedXmlTag ⟨"WRITE", by decide⟩ codeTrimmed))
      | .closed =>
        match ValidFilePath.fromString? path with
        | none => pushSeg { st with pending := .none } (mkInvalidPathErr path)
        | some vp =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            pushSeg { st with pending := .none } (.ok (.command (.write vp codeNes langResolved)))
    | .codeBlock attrs =>
      let (_, codeRaw) := extractXmlPayloadFromBody body
      let codeTrimmed := trimStr codeRaw
      let explicitLang := firstSomeOpt [findAttr attrs ["language", "lang"], findBareAttr attrs]
      let langResolved := match explicitLang with
        | some l => resolveMaybeExecLang l
        | none => .inl (detectExecLang codeTrimmed)
      match term with
      | .interrupted | .eof =>
        pushSeg { st with pending := .none } (.error (.unterminatedCodeBlock langResolved codeTrimmed))
      | .closed =>
        match nes? codeTrimmed with
        | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
        | some codeNes =>
          let pathOpt := findAttr attrs ["path", "file", "filename"]
          match pathOpt.bind ValidFilePath.fromString? with
          | some vp => pushSeg { st with pending := .none } (.ok (.command (.write vp codeNes langResolved)))
          | none =>
            let execLang := match langResolved with | .inl el => el | .inr _ => detectExecLang codeTrimmed
            let timeout := match st.pending with | .exec t => t | _ => ValidMinutesDuration.default1h
            pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))

  | .xmlToolCalls _ invokes _ _ _ =>
    let st := flushProse st
    match toolCallsToEntries (xmlInvokesToCalls invokes) with
    | some nel => pushSeg st (.ok (.toolCalls nel))
    | none => pushSeg st (.error .emptyToolCalls)

  | .jsonCandidate explicitHeader jsonText raw _ =>
    let trimmed := trimStr jsonText
    if explicitHeader then
      let st := flushProse st
      pushSeg st (mkToolCallsSegment trimmed)
    else
      match coerceCalls trimmed with
      | some calls =>
        match toolCallsToEntries calls with
        | some nel =>
          let st := flushProse st
          pushSeg st (.ok (.toolCalls nel))
        | none => appendProse st raw
      | none => appendProse st raw

-- ============================================================
-- ParseIt token fold + ParseResult -> ParseResult transformations
-- ============================================================

abbrev TokIter := Std.Iterators.Types.ArrayIterator Lexer.ResponseToken
abbrev TokP (α : Type) := Parser Error.Trivial TokIter Lexer.ResponseToken α

private def allTokensParser : TokP FoldState :=
  foldl processToken {} anyToken

def parseResponseRaw (input : String) : ParseResult :=
  if (trimStr input).isEmpty then []
  else
    let tokens := scanResponseTokens input
    match allTokensParser.parseArray tokens.toArray with
    | .ok finalSt => (flushProse finalSt).segmentsRev.toList
    | .error _ => []

/-- Pass 1: Attach `detectedPath` to `.code` blocks from preceding `.markdown` or comment header. -/
def attachDetectedPaths (result : ParseResult) : ParseResult :=
  let rec go (prevMd : Option String) : ParseResult → ParseResult
    | [] => []
    | (.ok (.markdown txt)) :: rest =>
      .ok (.markdown txt) :: go (some txt.toString) rest
    | (.ok (.code lang code none)) :: rest =>
      let fromMd := prevMd.bind fun m => extractPathFromLines (splitLines m)
      let fromComment := detectCommentPath code.toString
      let dp := (fromMd <|> fromComment).bind ValidFilePath.fromString?
      .ok (.code lang code dp) :: go none rest
    | seg :: rest =>
      seg :: go none rest
  go none result

/-- Pass 2: Promote a single explicit `.python` `.code` block (without path hint) containing `ailib`
    into `.command (.execute .python ...)` when there are no other commands or code blocks. -/
def promoteSingleAilibPython (result : ParseResult) : ParseResult :=
  let hasExplicitCmd := result.any fun
    | .ok (.command _) => true
    | .ok (.toolCalls _) => true
    | _ => false
  if hasExplicitCmd then result
  else
    let codeSegs : List (MaybeExecLang × NonEmptyString × Option ValidFilePath) := result.filterMap fun
      | .ok (.code lang code dp) => some (lang, code, dp)
      | _ => none
    match codeSegs with
    | [(.inl .python, code, none)] =>
      if containsWord code.toString "ailib" then
        result.map fun
          | .ok (.code (.inl .python) c none) =>
            .ok (.command (.execute .python c ValidMinutesDuration.default1h))
          | other => other
      else result
    | _ => result

/-- Pass 3: Resolve any remaining untagged `.code (.inr "") ...` via `detectExecLang`. -/
def resolveUntaggedCodeLangs (result : ParseResult) : ParseResult :=
  result.map fun
    | .ok (.code (.inr "") code dp) =>
      .ok (.code (.inl (detectExecLang code.toString)) code dp)
    | other => other

def parseResponse (input : String) : ParseResult :=
  parseResponseRaw input
  |> attachDetectedPaths
  |> promoteSingleAilibPython
  |> resolveUntaggedCodeLangs

end LeanServerParserModel
