module

public import ParseIt
public import Lean.Data.Json
public import AiResponseParser.Types
public import AiResponseParser.Lexer.Types
public import AiResponseParser.Lexer.Attrs
public import AiResponseParser.KnownCodeLanguages.LexSpec
public import AiResponseParser.StringUtils
public import AiResponseParser.LangDetect
public import AiResponseParser.MdExtractor
public import AiResponseParser.MultilineCodeBlocks
public import AiResponseParser.JsonToolProviders
public import AiResponseParser.ToolCallMapper
public import AiResponseParser.Lexer
public import AiResponseParser.Types.ToString
public import NonEmpty.String.Basic
public import NonEmpty.ListCorrectByConstruction.Basic
public import NonEmpty.StringSlice.Basic
public import LenientJsonParser

@[expose] public section

namespace AiResponseParser

open Lean
open ParseIt
open NonEmpty.String
open NonEmpty.ListCorrectByConstruction
open NonEmpty.StringSlice
open AiResponseParser.Lexer
open AiResponseParser.KnownCodeLanguages

-- ============================================================
-- Language / timeout / attribute helpers
-- ============================================================

def resolveMaybeExecLang (raw : String.Slice) : MaybeLang :=
  MaybeLang.ofSlice raw.trimAscii.copy.toLower

def resolveTimeout (raw : String) : ValidMinutesDuration :=
  (ValidMinutesDuration.parse? raw).getD ValidMinutesDuration.default1h


def firstSomeOpt {α : Type} : List (Option α) → Option α
  | [] => none
  | some x :: _ => some x
  | none :: xs => firstSomeOpt xs


def stripEdgeNewlines (s : String) : String :=
  let s1 := if s.startsWith "\n" then (s.drop 1).toString else s
  if s1.endsWith "\n" then (s1.dropEnd 1).toString else s1

def xmlInvokesToCalls (dialect : XmlToolDialect) (invokes : Array XmlToolInvoke) : List ExtractedToolCall :=
  invokes.toList.mapIdx fun idx inv =>
    let argsJson : Json :=
      match inv.rawArgsJson? with
      | some rawJson =>
        match LenientJsonParser.parseJsonLenient rawJson.copy with
        | some j => if (match j with | .obj _ => true | _ => false) then j else Json.mkObj []
        | none => Json.mkObj []
      | none =>
        let deepSeekArguments? :=
          if dialect == .deepseekDsml then
            match inv.params.toList with
            | [param] =>
              if param.name.copy == "arguments" then
                let rawVal := stripEdgeNewlines param.value.copy
                some <| match LenientJsonParser.parseJsonLenient rawVal.trimAscii.copy with
                  | some (.obj o) => Json.obj o
                  | _ => Json.mkObj []
              else none
            | _ => none
          else none
        match deepSeekArguments? with
        | some args => args
        | none =>
          let pairs : List (String × Json) := inv.params.toList.map fun p =>
            let rawVal : String := stripEdgeNewlines p.value.copy
            let jv : Json :=
              match LenientJsonParser.parseJsonSafe rawVal.trimAscii.copy with
              | some (.obj o) => .obj o
              | some (.arr a) => .arr a
              | _ => .str rawVal
            (p.name.copy, jv)
          Json.mkObj pairs
    { name := inv.name
      args := argsJson
      basePath := [.index idx] }

-- ============================================================
-- Fold state for Lexer.ResponseToken -> ParseResult
-- ============================================================

inductive PendingState where
  | none
  | exec (timeout : ValidMinutesDuration)
  | write (path : ValidFilePath)
  deriving BEq

structure FoldState where
  segmentsRev : Array (Except ErroredSegment Segment) := #[]
  pending : PendingState := .none
  abandonedWritePath : Option ValidFilePath := none
  proseAcc : String := ""

def nes? (s : String.Slice) : Option NonEmptyStringSlice :=
  NonEmptyStringSlice.fromSlice? s

def pushSeg (st : FoldState) (seg : Except ErroredSegment Segment) : FoldState :=
  { st with segmentsRev := st.segmentsRev.push seg }

def flushCommandProse (st : FoldState) : FoldState :=
  let trimmed := st.proseAcc.trimAscii
  match nes? trimmed with
  | none => { st with proseAcc := "" }
  | some nesVal =>
    { st with
      segmentsRev := st.segmentsRev.push (.ok (.markdown nesVal))
      proseAcc := "" }

def appendProse (st : FoldState) (txt : String.Slice) : FoldState :=
  let cleared := if txt.trimAscii.isEmpty then st.abandonedWritePath else none
  { st with proseAcc := st.proseAcc ++ txt.copy, abandonedWritePath := cleared }

def mkInvalidPathErr (raw : String.Slice) : Except ErroredSegment Segment :=
  let reason : NonEmptyStringSlice := ⟨"invalid_path".toSlice, by simp⟩
  let rawNes : NonEmptyStringSlice := (nes? raw).getD ⟨"?".toSlice, by simp⟩
  .error (.invalidCommand reason rawNes)

def mkToolCallsSegment (codeTrimmed : String.Slice) : Except ErroredSegment Segment :=
  if codeTrimmed.isEmpty || isEmptyToolCallJson codeTrimmed.copy then
    .error .emptyToolCalls
  else
    match coerceCalls codeTrimmed.copy with
    | some calls =>
      match toolCallsToEntries calls with
      | some nel => .ok (.toolCalls nel)
      | none => .error .emptyToolCalls
    | none =>
      let err : UnsupportedToolCommand := { path := [], name := "".toSlice, reason := .malformedArguments }
      .ok (.toolCalls ⟨.error err, []⟩)

def extractXmlPayloadFromBody (body : XmlBody) : Option String.Slice × String.Slice :=
  match body with
  | .raw text => (none, text)
  | .fenced info code => (info.langToken?, code)

def resolveToExec (lang : MaybeLang) (code : String.Slice) : ExecutableByServerCodeLang :=
  match lang with
  | .known (.executable el) => el
  | _ => detectExecLangSlice code

def resolveXmlExecLang (attrs : List TagAttr) (innerLang? : Option String.Slice)
    (outerLang? : Option String.Slice) (code : String.Slice) : MaybeLang :=
  let explicit? := firstSomeOpt [
    findTagAttr attrs ["language", "lang"],
    findBareTagAttr attrs
  ]
  match explicit? with
  | some l => resolveMaybeExecLang l
  | none =>
    match innerLang? with
    | some l =>
      match resolveMaybeExecLang l with
      | .unknownOrEmpty s =>
        if s.isEmpty then .known (.executable (detectExecLangSlice code))
        else .unknownOrEmpty s
      | other => other
    | none =>
      match outerLang? with
      | some l =>
        match resolveMaybeExecLang l with
        | .unknownOrEmpty s =>
          if s.isEmpty then .known (.executable (detectExecLangSlice code))
          else .unknownOrEmpty s
        | other => other
      | none => .known (.executable (detectExecLangSlice code))

def processXmlExecute (st : FoldState) (attrsRaw : String.Slice) (body : XmlBody)
    (term : XmlTermination) (outerLang? : Option String.Slice := none) : FoldState :=
  let attrs := (parseTagAttrsSlice attrsRaw).toList
  let (innerLang?, codeRaw) := extractXmlPayloadFromBody body
  let codeTrimmed := codeRaw.trimAscii
  let langResolved := resolveXmlExecLang attrs innerLang? outerLang? codeTrimmed
  match term with
  | .interrupted | .eof =>
    let timeout : Except ValidMinutesDuration String.Slice :=
      match findTagAttr attrs ["timeout"] with
      | some t =>
        match ValidMinutesDuration.parse? t.copy with
        | some v => .error v
        | none => .ok t
      | none => .ok "".toSlice
    pushSeg { st with pending := .none } (.error (.unterminatedXmlTagOfCommand
      (.execute langResolved codeTrimmed timeout)))
  | .closed =>
    match nes? codeTrimmed with
    | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
    | some codeNes =>
      let execLang := resolveToExec langResolved codeTrimmed
      let timeout := match findTagAttr attrs ["timeout"] with
        | some t => resolveTimeout t.copy
        | none => ValidMinutesDuration.default1h
      pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))

def processToken (st : FoldState) (tok : Lexer.ResponseToken) : FoldState :=
  match tok with
  | .prose text _ =>
    appendProse st text

  | .directive dir _ _ =>
    let st := flushCommandProse st
    match dir with
    | .cd p =>
      match ValidFilePath.fromString? p.copy with
      | some vp => pushSeg { st with pending := .none } (.ok (.command (.cd vp)))
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .delete p =>
      match ValidFilePath.fromString? p.copy with
      | some vp => pushSeg { st with pending := .none } (.ok (.command (.delete vp)))
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .write p =>
      match ValidFilePath.fromString? p.copy with
      | some vp => { st with pending := .write vp }
      | none => pushSeg { st with pending := .none } (mkInvalidPathErr p)
    | .execute timeout? =>
      { st with pending := .exec (resolveTimeout (timeout?.getD "1h".toSlice).copy) }
    | .ignorePrev =>
      let abandoned := match st.pending with | .write vp => some vp | _ => none
      pushSeg { st with pending := .none, abandonedWritePath := abandoned } (.ok .ignorePrev)

  | .fence info body closed _ _ =>
    let st := flushCommandProse st
    let langTag := info.langToken?.getD "".toSlice
    let langResolved := resolveMaybeExecLang langTag
    if !closed then
      let errLang :=
        if langResolved == .unknownOrEmpty "".toSlice && !(body.trimAscii.isEmpty) then
          .known (.executable (detectExecLangSlice body))
        else langResolved
      pushSeg { st with pending := .none } (.error (.unterminatedFence errLang body))
    else
      let isDoc := (info.knownLang?.map (·.lexSpec.isDocFence)).getD false
      match (if !isDoc && st.pending == .none then parseEmbeddedXmlCommand? body else none) with
      | some (.xmlBlock (.execute attrs) xBody term _ _) =>
        processXmlExecute st attrs xBody term info.langToken?
      | _ =>
        let codeTrimmed := body.trimAscii
        match st.pending with
        | .write path =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            let finalLang :=
              match langResolved with
              | .unknownOrEmpty s => if s.isEmpty then .known (.nonExecutable .text) else langResolved
              | other => other
            pushSeg { st with pending := .none } (.ok (.command (.write path codeNes finalLang)))
        | .exec timeout =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            let execLang := resolveToExec langResolved codeTrimmed
            pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))
        | .none =>
          if langResolved == .unknownOrEmpty "tool_calls".toSlice then
            pushSeg st (mkToolCallsSegment codeTrimmed)
          else
            match nes? codeTrimmed with
            | none => pushSeg st (.error (.emptyCodeBlock langResolved))
            | some codeNes =>
              pushSeg { st with abandonedWritePath := none } (.ok (.code langResolved codeNes st.abandonedWritePath))

  | .xmlBlock kind body term _ _ =>
    let st := flushCommandProse st
    match kind with
    | .execute attrs =>
      processXmlExecute st attrs body term none
    | .write path =>
      let (innerLang?, codeRaw) := extractXmlPayloadFromBody body
      let codeTrimmed := codeRaw.trimAscii
      let langResolved := match innerLang? with
        | some l => resolveMaybeExecLang l
        | none => .known (.nonExecutable .text)
      match term with
      | .interrupted | .eof =>
        let pathResult : Except String.Slice ValidFilePath :=
          match ValidFilePath.fromString? path.copy with
          | some vp => .ok vp
          | none => .error path
        pushSeg { st with pending := .none } (.error (.unterminatedXmlTagOfCommand
          (.write pathResult codeTrimmed langResolved)))
      | .closed =>
        match ValidFilePath.fromString? path.copy with
        | none => pushSeg { st with pending := .none } (mkInvalidPathErr path)
        | some vp =>
          match nes? codeTrimmed with
          | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
          | some codeNes =>
            pushSeg { st with pending := .none } (.ok (.command (.write vp codeNes langResolved)))
    | .codeBlock attrs =>
      let (_, codeRaw) := extractXmlPayloadFromBody body
      let codeTrimmed := codeRaw.trimAscii
      let attrsList := (parseTagAttrsSlice attrs).toList
      let explicitLang := firstSomeOpt [
        findTagAttr attrsList ["language", "lang"],
        findBareTagAttr attrsList
      ]
      let langResolved := match explicitLang with
        | some l => resolveMaybeExecLang l
        | none => .known (.executable (detectExecLangSlice codeTrimmed))
      match term with
      | .interrupted | .eof =>
        pushSeg { st with pending := .none } (.error (.unterminatedCodeBlock langResolved codeTrimmed))
      | .closed =>
        match nes? codeTrimmed with
        | none => pushSeg { st with pending := .none } (.error (.emptyCodeBlock langResolved))
        | some codeNes =>
          let pathOpt := findTagAttr attrsList ["path", "file", "filename"]
          match pathOpt.bind (fun s => ValidFilePath.fromString? s.copy) with
          | some vp => pushSeg { st with pending := .none } (.ok (.command (.write vp codeNes langResolved)))
          | none =>
            let execLang := resolveToExec langResolved codeTrimmed
            let timeout := match st.pending with | .exec t => t | _ => ValidMinutesDuration.default1h
            pushSeg { st with pending := .none } (.ok (.command (.execute execLang codeNes timeout)))

  | .xmlToolCalls dialect invokes _ _ _ =>
    let st := flushCommandProse st
    match toolCallsToEntries (xmlInvokesToCalls dialect invokes) with
    | some nel => pushSeg st (.ok (.toolCalls nel))
    | none => pushSeg st (.error .emptyToolCalls)

  | .jsonCandidate explicitHeader jsonText raw _ =>
    let trimmed := jsonText.trimAscii
    if explicitHeader then
      let st := flushCommandProse st
      pushSeg st (mkToolCallsSegment trimmed)
    else
      match coerceCalls trimmed.copy with
      | some calls =>
        match toolCallsToEntries calls with
        | some nel =>
          let st := flushCommandProse st
          pushSeg st (.ok (.toolCalls nel))
        | none => appendProse st raw
      | none => appendProse st raw

-- ============================================================
-- ParseIt token fold + ParseResult -> ParseResult transformations
-- ============================================================

abbrev TokIter := Std.Iterators.Types.ArrayIterator Lexer.ResponseToken
abbrev TokP (α : Type) := Parser Error.Trivial TokIter Lexer.ResponseToken α

def allTokensParser : TokP FoldState :=
  foldl processToken {} anyToken

def parseResponseRaw (input : String) : ParseResult :=
  if input.trimAscii.isEmpty then []
  else
    let tokens := scanResponseTokens input.toSlice
    match allTokensParser.parseArray tokens.toArray with
    | .ok finalSt => (flushCommandProse finalSt).segmentsRev.toList
    | .error _ => []

def stripFirstCommentLine (code : NonEmptyStringSlice) : NonEmptyStringSlice := Id.run do
  let afterFirst := (code.toSlice.dropWhile (· != '\n')).drop 1
  if afterFirst.trimAscii.isEmpty then
    return code
  let mut lineStart := afterFirst.startPos
  for ⟨p, hp⟩ in afterFirst.positions do
    let c := p.get hp
    if c == '\n' then
      lineStart := p.next hp
    else if !c.isWhitespace then
      let rest := afterFirst.sliceFrom lineStart
      return (NonEmptyStringSlice.fromSlice? rest).getD code
  return code

/-- Pass 1: Attach `detectedPath` to `.code` blocks from preceding `.markdown` or comment header. -/
def attachDetectedPaths (result : ParseResult) : ParseResult :=
  let rec go (prevMd : Option String) : ParseResult → ParseResult
    | [] => []
    | (.ok (.markdown txt)) :: rest =>
      .ok (.markdown txt) :: go (some txt.toString) rest
    | (.ok (.code lang code none)) :: rest =>
      let fromMd := prevMd.bind fun m => extractPathFromLines (m.split '\n')
      let fromComment := detectCommentPathSlice code.toSlice
      let dp := (fromMd <|> fromComment).bind (fun s => ValidFilePath.fromString? s.copy)
      let code' :=
        if dp.isSome && fromComment.isSome then
          stripFirstCommentLine code
        else code
      .ok (.code lang code' dp) :: go none rest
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
    let codeSegs : List (MaybeLang × NonEmptyStringSlice × Option ValidFilePath) := result.filterMap fun
      | .ok (.code lang code dp) => some (lang, code, dp)
      | _ => none
    match codeSegs with
    | [(.known (.executable .python), code, none)] =>
      if containsWord code.toSlice "ailib".toSlice then
        result.map fun
          | .ok (.code (.known (.executable .python)) c none) =>
            .ok (.command (.execute .python c ValidMinutesDuration.default1h))
          | other => other
      else result
    | _ => result

/-- Pass 3: Resolve any remaining untagged `.code (.unknownOrEmpty "") ...` via `detectExecLang`. -/
def resolveUntaggedCodeLangs (result : ParseResult) : ParseResult :=
  result.map fun
    | .ok (.code (.unknownOrEmpty s) code dp) =>
      if s.isEmpty then
        .ok (.code (.known (.executable (detectExecLangSlice code.toSlice))) code dp)
      else
        .ok (.code (.unknownOrEmpty s) code dp)
    | other => other

def parseResponse (input : String) : ParseResult :=
  parseResponseRaw input
  |> attachDetectedPaths
  |> promoteSingleAilibPython
  |> resolveUntaggedCodeLangs

end AiResponseParser
