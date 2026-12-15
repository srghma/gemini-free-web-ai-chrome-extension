import LeanServerParserModel.Types
import LeanServerParserModel.StringUtils
import LeanServerParserModel.LangDetect
import LeanServerParserModel.MdExtractor
import LeanServerParserModel.JsonScan

namespace LeanServerParserModel

private def defaultCommandTimeout : String := "1h"
private def docFenceLangs : List String := ["md", "markdown", "xml", "html"]

private def stripAttrQuotes (raw : String) : String :=
  stripOuterQuotes raw

private structure ExecuteTagAttrs where
  timeout : String
  lang : Option String

private def isLangToken (s : String) : Bool :=
  !s.isEmpty && s.toList.all (fun c => isAsciiAlnum c || c == '_' || c == '-')

private def parseExecuteTagAttrs (rawAttrs : String) : ExecuteTagAttrs :=
  let t := trimStr rawAttrs
  if t.isEmpty then { timeout := defaultCommandTimeout, lang := none }
  else
    (splitWs t).foldl (fun acc tok =>
      match stripPrefixCI? tok "timeout=" with
      | some v =>
        let cleaned := stripAttrQuotes v
        { acc with timeout := if cleaned.isEmpty then defaultCommandTimeout else cleaned }
      | none =>
        match firstSomeOpt [stripPrefixCI? tok "language=", stripPrefixCI? tok "lang="] with
        | some v =>
          let cleaned := toLowerAscii (stripAttrQuotes v)
          if cleaned.isEmpty then acc else { acc with lang := some cleaned }
        | none =>
          if isLangToken tok then { acc with lang := some (toLowerAscii tok) }
          else acc
    ) { timeout := defaultCommandTimeout, lang := none }

private structure CodeBlockTagAttrs where
  lang : Option String
  path : Option String

private def parseCodeBlockTagAttrs (rawAttrs : String) : CodeBlockTagAttrs :=
  let t := trimStr rawAttrs
  if t.isEmpty then { lang := none, path := none }
  else
    (splitWs t).foldl (fun acc tok =>
      match firstSomeOpt [stripPrefixCI? tok "language=", stripPrefixCI? tok "lang="] with
      | some v =>
        let cleaned := toLowerAscii (stripAttrQuotes v)
        if cleaned.isEmpty then acc else { acc with lang := some cleaned }
      | none =>
        match firstSomeOpt [stripPrefixCI? tok "filename=", stripPrefixCI? tok "file=", stripPrefixCI? tok "path="] with
        | some v =>
          let cleaned := stripAttrQuotes v
          if cleaned.isEmpty then acc else { acc with path := some cleaned }
        | none => acc
    ) { lang := none, path := none }

private def detectCommentPath (code : String) : Option String :=
  let firstLine :=
    match splitLines (normalizeNewlines code) with
    | l :: _ => trimStr l
    | [] => ""
  if firstLine.isEmpty then none
  else match matchFileBanner firstLine with
  | some b => some b
  | none => match matchWriteDirective firstLine with
  | some w => some w
  | none =>
    let rest? := firstSomeOpt [
      stripPrefix? firstLine "//",
      stripPrefix? firstLine "#",
      stripPrefix? firstLine "--",
      stripPrefix? firstLine ";",
      stripPrefix? firstLine "%"
    ]
    match rest? with
    | none => none
    | some r =>
      let r1 := trimLeftStr r
      let r2 := match stripPrefixCI? r1 "file:" with
        | some after => trimLeftStr after
        | none => r1
      let cand := trimStr r2
      if !cand.isEmpty && !cand.toList.any isWsChar &&
         (cand.contains '.' || cand.contains '/') &&
         !(startsWithCI cand "http://" || startsWithCI cand "https://") then
        some cand
      else none

private def isToolCallJson (candidate : String) : Bool :=
  (parseJsonLenient candidate >>= (fun p => callsFromData p 0)).isSome

private def normalizeFenceLang (raw : String) : String :=
  let norm := toLowerAscii (trimStr raw)
  if norm == "text" || norm == "txt" then "" else norm

private def isClosingFenceLine (trimmed : String) : Bool :=
  if !trimmed.startsWith "```" then false
  else
    let rest := String.ofList (trimmed.toList.drop 3)
    rest.toList.all isWsChar

private def extractXmlPayload (kind : XmlKind) (bodyLines : List String)
    (explicitLang : Option String := none) (outerFenceLang : String := "") : String × String :=
  let arr := bodyLines.toArray
  let firstIdx? := (List.range arr.size).find? (fun k => !(trimStr arr[k]!).isEmpty)
  let (innerLang, code) :=
    match firstIdx? with
    | none => ("", trimStr (joinWith "\n" bodyLines))
    | some firstIdx =>
      let firstTrimmed := trimStr arr[firstIdx]!
      if firstTrimmed.startsWith "```" then
        let fenceTag := toLowerAscii (trimStr (String.ofList (firstTrimmed.toList.drop 3)))
        let rec findLast (k : Nat) : Nat :=
          if k <= firstIdx then firstIdx
          else if !(trimStr arr[k]!).isEmpty then k
          else findLast (k - 1)
        let lastIdx := if arr.size > 0 then findLast (arr.size - 1) else firstIdx
        let lastTrimmed := trimStr arr[lastIdx]!
        if lastIdx > firstIdx && isClosingFenceLine lastTrimmed then
          let slice := (List.range (lastIdx - firstIdx - 1)).map (fun off => arr[firstIdx + 1 + off]!)
          (fenceTag, trimStr (joinWith "\n" slice))
        else ("", trimStr (joinWith "\n" bodyLines))
      else ("", trimStr (joinWith "\n" bodyLines))
  match kind with
  | .write => (if innerLang.isEmpty then "text" else innerLang, code)
  | .execute =>
    let preferred :=
      match explicitLang with
      | some l => l
      | none =>
        let l1 := normalizeFenceLang innerLang
        if !l1.isEmpty then l1
        else
          let l2 := normalizeFenceLang outerFenceLang
          if !l2.isEmpty then l2
          else (detectExecLang code).toString
    (preferred, code)

-- XML tag matchers

private def stripXmlCloseSuffixCI? (s tagName : String) : Option String :=
  let cs := (trimSpacesOnly s).toList
  let rev := cs.reverse
  match rev with
  | '>' :: restRev =>
    let afterWsRev := restRev.dropWhile isWsChar
    let tRev := (toLowerAscii tagName).toList.reverse
    if startsWithCharsCI afterWsRev tRev then
      let beforeTagRev := afterWsRev.drop tRev.length
      match beforeTagRev with
      | '/' :: '<' :: innerRev => some (String.ofList innerRev.reverse)
      | _ => none
    else none
  | _ => none

private def matchXmlOpenPrefix? (line tagName : String) : Option (String × String) :=
  let s := String.ofList (line.toList.dropWhile isSpaceOrTab)
  match stripPrefixCI? s ("<" ++ tagName) with
  | none => none
  | some afterTag =>
    match afterTag.toList with
    | '>' :: rest => some ("", String.ofList rest)
    | c :: rest =>
      if isWsChar c then
        let cs := (c :: rest)
        let beforeGt := cs.takeWhile (· != '>')
        let fromGt := cs.dropWhile (· != '>')
        match fromGt with
        | '>' :: afterGt => some (String.ofList beforeGt, String.ofList afterGt)
        | _ => none
      else none
    | [] => none

private def matchXmlSingle (line tagName : String) : Option (String × String) :=
  match matchXmlOpenPrefix? line tagName with
  | none => none
  | some (attrs, rest) =>
    match stripXmlCloseSuffixCI? rest tagName with
    | some inner => some (trimStr attrs, inner)
    | none => none

private def matchXmlOpenLine (line tagName : String) : Option String :=
  match matchXmlOpenPrefix? line tagName with
  | none => none
  | some (attrs, rest) =>
    if rest.toList.all isSpaceOrTab then some (trimStr attrs) else none

private def isXmlCloseLine (line tagName : String) : Bool :=
  match stripXmlCloseSuffixCI? line tagName with
  | some lead => lead.toList.all isSpaceOrTab
  | none => false

private def matchXmlInlineClose (line tagName : String) : Option String :=
  stripXmlCloseSuffixCI? line tagName

private def matchXmlWriteSingle (line : String) : Option (String × String) :=
  match matchXmlSingle line "WRITE" with
  | none => none
  | some (attrs, inner) =>
    if attrs.isEmpty || attrs.toList.any isWsChar then none
    else some (attrs, inner)

private def matchXmlWriteOpen (line : String) : Option String :=
  match matchXmlOpenLine line "WRITE" with
  | none => none
  | some attrs =>
    if attrs.isEmpty || attrs.toList.any isWsChar then none
    else some attrs

private def matchSimpleXmlTag (trimmed tagName : String) : Option String :=
  let openTag := "<" ++ tagName ++ ">"
  let closeTag := "</" ++ tagName ++ ">"
  match stripPrefixCI? trimmed openTag with
  | none => none
  | some rest =>
    match stripSuffixCI? rest closeTag with
    | none => none
    | some inner =>
      if inner.isEmpty || inner.contains '<' then none
      else some (trimStr inner)

private def isValidTimeoutStr (s : String) : Bool :=
  if s.isEmpty then false
  else
    let cs := s.toList
    let (body, unitOk) := match cs.reverse with
      | c :: r =>
        if c == 's' || c == 'm' || c == 'h' || c == 'd' then (r.reverse, true)
        else (cs, true)
      | [] => ([], false)
    if !unitOk || body.isEmpty then false
    else
      let parts := (String.ofList body).splitOn "."
      match parts with
      | [a] => !a.isEmpty && a.toList.all isAsciiDigit
      | [a, b] => !a.isEmpty && !b.isEmpty && a.toList.all isAsciiDigit && b.toList.all isAsciiDigit
      | _ => false

private def parseDirectiveLine (trimmed : String) : Option Directive :=
  if trimmed.isEmpty then none
  else if trimmed == "IGNORE_PREV" then some .ignorePrev
  else match matchSimpleXmlTag trimmed "DELETE" with
  | some p => some (.delete p)
  | none => match matchSimpleXmlTag trimmed "CD" with
  | some p => some (.cd p)
  | none =>
    match stripPrefixCI? trimmed "CD" with
    | some afterCd =>
      let ok := match afterCd.toList with
        | c :: _ => isWsChar c
        | [] => false
      if ok then
        let p := stripOuterQuotes afterCd
        if !p.isEmpty && !p.contains '\n' && !p.contains '\r' then some (.cd p) else none
      else none
    | none =>
      match stripPrefixCI? trimmed "DELETE" with
      | some afterDel =>
        let ok := match afterDel.toList with
          | c :: _ => isWsChar c
          | [] => false
        if ok then
          let cand := stripMatchingQuotesOrBackticks (trimStr afterDel)
          if !cand.isEmpty && !cand.toList.any (fun ch => isWsChar ch || ch == '\'' || ch == '"' || ch == '`') then
            some (.delete cand)
          else none
        else none
      | none =>
        match matchWriteDirective trimmed with
        | some p => some (.write p)
        | none =>
          if eqIgnoreCase trimmed "EXECUTE" then some (.execute defaultCommandTimeout)
          else match stripPrefixCI? trimmed "EXECUTE(timeout=" with
          | some rest =>
            match stripSuffixCI? rest ")" with
            | some tv => if isValidTimeoutStr tv then some (.execute tv) else none
            | none => none
          | none => none

-- <escape> helpers

private def matchEscapeOpenPrefix? (line : String) : Option String :=
  let s := String.ofList (line.toList.dropWhile isSpaceOrTab)
  match stripPrefixCI? s "<escape" with
  | none => none
  | some after =>
    let rest := after.toList.dropWhile isWsChar
    match rest with
    | '>' :: more => some (String.ofList more)
    | _ => none

private def isEscapeOpenOnly (line : String) : Bool :=
  match matchEscapeOpenPrefix? line with
  | some rest => rest.toList.all isSpaceOrTab
  | none => false

private def stripEscapeCloseSuffix? (line : String) : Option String :=
  stripXmlCloseSuffixCI? line "escape"

private def isEscapeCloseOnly (line : String) : Bool :=
  match stripEscapeCloseSuffix? line with
  | some lead => lead.toList.all isSpaceOrTab
  | none => false

private def matchEscapeWrap? (line : String) : Option String :=
  match matchEscapeOpenPrefix? line with
  | none => none
  | some afterOpen => stripEscapeCloseSuffix? afterOpen

private def isXmlCommandOrDirective (trimmed : String) : Bool :=
  (matchXmlSingle trimmed "EXECUTE").isSome ||
  (matchXmlWriteSingle trimmed).isSome ||
  (matchXmlSingle trimmed "CodeBlock").isSome ||
  (parseDirectiveLine trimmed).isSome

private def isXmlOpenOrDirective (trimmed : String) : Bool :=
  (matchXmlOpenLine trimmed "EXECUTE").isSome ||
  (matchXmlWriteOpen trimmed).isSome ||
  (matchXmlOpenLine trimmed "CodeBlock").isSome ||
  (parseDirectiveLine trimmed).isSome

private def unwrapEscapeLines (lines : List String) : List String :=
  let rec go (sliced : List String) (fuel : Nat) : List String :=
    match fuel with
    | 0 => sliced
    | fuel' + 1 =>
      match sliced with
      | [] => []
      | [single] =>
        match matchEscapeWrap? single with
        | some inner => go [trimStr inner] fuel'
        | none => sliced
      | first :: rest =>
        let last := sliced.getLast!
        let mid := (rest.reverse.drop 1).reverse
        let next? : Option (List String) :=
          if isEscapeOpenOnly first && isEscapeCloseOnly last then some mid
          else match matchEscapeOpenPrefix? first, stripEscapeCloseSuffix? last with
          | some fRest, some lLead => some ([fRest] ++ mid ++ [lLead])
          | _, _ => none
        match next? with
        | none => sliced
        | some nxt =>
          let trimmed := (nxt.dropWhile (fun l => (trimStr l).isEmpty)).reverse.dropWhile (fun l => (trimStr l).isEmpty) |>.reverse
          go trimmed fuel'
  go lines (lines.length + 2)

private structure InlineCloseSnap where
  bodyLen : Nat
  lineIdx : Nat
  lead : String
  closedEscape : Bool

private inductive ScannerMode where
  | top
  | fence (fenceLang : String) (startOffset : Nat) (linesRev : List String)
  | xml (tag : XmlKind) (timeout : String) (explicitLang : Option String) (writePath : String)
      (startOffset : Nat) (bodyRev : List String) (inBodyFence : Bool) (tentativeClose : Option InlineCloseSnap)
  | codeblock (language : Option String) (path : Option String) (startOffset : Nat) (bodyRev : List String)

private structure ScanState where
  tokensRev : List ResponseToken := []
  recentProseRev : List String := []
  mode : ScannerMode := .top
  blockIdx : Nat := 0
  escapeDepth : Nat := 0

private def computeLineOffsets (lines : List String) : Array Nat :=
  let (offsRev, _) := lines.foldl (fun (acc : List Nat × Nat) l =>
    let (os, off) := acc
    (off :: os, off + l.length + 1)
  ) ([], 0)
  offsRev.reverse.toArray

private def emitXmlToken (st : ScanState) (turnId : String) (kind : XmlKind) (timeout : String)
    (explicitLang : Option String) (outerFenceLang : String) (writePath : String)
    (body : List String) (raw : String) : ScanState :=
  let (language, code) := extractXmlPayload kind body explicitLang outerFenceLang
  let tok : ResponseToken := .xmlCommand
    s!"{turnId}_c_{st.blockIdx}"
    kind
    language
    code
    (if kind == .execute then timeout else "10s")
    (if kind == .write then writePath else "")
    raw
  { st with
    tokensRev := tok :: st.tokensRev
    recentProseRev := []
    blockIdx := st.blockIdx + 1 }

private def emitCodeBlockTagToken (st : ScanState) (turnId : String) (language path : Option String)
    (bodyLines : List String) (closed : Bool) (raw : String) : ScanState :=
  let code := trimStr (joinWith "\n" bodyLines)
  let resolvedLang := match language with | some l => l | none => (detectExecLang code).toString
  let detectedPath := match path with
    | some p => some p
    | none =>
      match extractPathFromLines st.recentProseRev.reverse with
      | some p => some p
      | none => detectCommentPath code
  let tok : ResponseToken := .codeBlock
    s!"{turnId}_c_{st.blockIdx}"
    .fenced
    resolvedLang
    code
    closed
    raw
    detectedPath
  { st with
    tokensRev := tok :: st.tokensRev
    recentProseRev := []
    blockIdx := st.blockIdx + 1 }

private def tryEmitFencedXmlExecute (st : ScanState) (turnId fenceLang : String)
    (bodyLines : List String) (raw : String) : Option ScanState :=
  if docFenceLangs.contains fenceLang then none
  else
    let nonEmpty := (bodyLines.dropWhile (fun l => (trimStr l).isEmpty)).reverse.dropWhile (fun l => (trimStr l).isEmpty) |>.reverse
    if nonEmpty.isEmpty then none
    else
      let sliced := unwrapEscapeLines nonEmpty
      match sliced with
      | [] => none
      | [single] =>
        match matchXmlSingle single "EXECUTE" with
        | none => none
        | some (rawAttrs, inner) =>
          let attrs := parseExecuteTagAttrs rawAttrs
          some (emitXmlToken st turnId .execute attrs.timeout attrs.lang fenceLang "" [inner] raw)
      | first :: rest =>
        let last := sliced.getLast!
        let mid := (rest.reverse.drop 1).reverse
        match matchXmlOpenLine first "EXECUTE", isXmlCloseLine last "EXECUTE" with
        | some rawAttrs, true =>
          let attrs := parseExecuteTagAttrs rawAttrs
          some (emitXmlToken st turnId .execute attrs.timeout attrs.lang fenceLang "" mid raw)
        | _, _ => none

private def tryConsumeJsonBlock (st : ScanState) (turnId : String) (linesArr : Array String)
    (lineOffsets : Array Nat) (normArr : Array Char) (startLineIdx rawStartOffset : Nat)
    (requireToolCallShape : Bool) : Option (ScanState × Nat) :=
  let line := linesArr[startLineIdx]!
  let trimmedStart := line.toList.dropWhile isWsChar
  match trimmedStart with
  | [] => none
  | ch :: _ =>
    if ch != '[' && ch != '{' then none
    else
      let leadingWs := line.length - trimmedStart.length
      let jsonStartOffset := lineOffsets[startLineIdx]! + leadingWs
      match matchBracketArr normArr jsonStartOffset with
      | none => none
      | some endOffset =>
        let code := sliceChars normArr jsonStartOffset (endOffset + 1)
        if requireToolCallShape && !isToolCallJson code then none
        else
          let raw := sliceChars normArr rawStartOffset (endOffset + 1)
          let tok : ResponseToken := .codeBlock
            s!"{turnId}_c_{st.blockIdx}"
            .toolCalls
            "tool_calls"
            code
            true
            raw
            none
          let st' : ScanState := { st with
            tokensRev := tok :: st.tokensRev
            recentProseRev := []
            blockIdx := st.blockIdx + 1 }
          let rec advanceLine (idx fuel : Nat) : Nat :=
            match fuel with
            | 0 => idx
            | fuel' + 1 =>
              if idx + 1 < linesArr.size && lineOffsets[idx + 1]! <= endOffset then
                advanceLine (idx + 1) fuel'
              else idx
          let lastLineIdx := advanceLine startLineIdx (linesArr.size - startLineIdx + 1)
          some (st', lastLineIdx)

private def isToolCallsHeader (trimmed : String) : Bool :=
  eqIgnoreCase trimmed "tool_calls" || eqIgnoreCase trimmed "tool_calls:"

private def stepTopLine (st : ScanState) (turnId : String) (linesArr : Array String)
    (lineOffsets : Array Nat) (normArr : Array Char) (i : Nat) : ScanState × Nat :=
  let line := linesArr[i]!
  let lineStartOffset := lineOffsets[i]!

  -- Handle <escape> wrappers
  let escAction : Sum ScanState (String × ScanState) :=
    match matchEscapeWrap? line with
    | some inner =>
      let innerTrim := trimStr inner
      if isXmlCommandOrDirective innerTrim then
        .inr (innerTrim, st)
      else
        .inr (line, st)
    | none =>
      if isEscapeOpenOnly line then
        .inl { st with escapeDepth := st.escapeDepth + 1 }
      else if st.escapeDepth > 0 && isEscapeCloseOnly line then
        .inl { st with escapeDepth := st.escapeDepth - 1 }
      else
        match matchEscapeOpenPrefix? line with
        | some rest =>
          if isXmlOpenOrDirective (trimStr rest) then
            .inr (rest, { st with escapeDepth := st.escapeDepth + 1 })
          else
            if st.escapeDepth > 0 then
              match stripEscapeCloseSuffix? line with
              | some lead =>
                if isXmlCommandOrDirective (trimStr lead) then
                  .inr (lead, { st with escapeDepth := st.escapeDepth - 1 })
                else .inr (line, st)
              | none => .inr (line, st)
            else .inr (line, st)
        | none =>
          if st.escapeDepth > 0 then
            match stripEscapeCloseSuffix? line with
            | some lead =>
              if isXmlCommandOrDirective (trimStr lead) then
                .inr (lead, { st with escapeDepth := st.escapeDepth - 1 })
              else .inr (line, st)
            | none => .inr (line, st)
          else .inr (line, st)

  match escAction with
  | .inl st' => (st', i + 1)
  | .inr (workLine, st1) =>
    let workTrimmed := trimStr workLine
    if workTrimmed.startsWith "```" then
      let fenceLang := toLowerAscii (trimStr (String.ofList (workTrimmed.toList.drop 3)))
      ({ st1 with mode := .fence fenceLang lineStartOffset [] }, i + 1)
    else if isToolCallsHeader workTrimmed then
      let rec findNextNonEmpty (k fuel : Nat) : Option Nat :=
        match fuel with
        | 0 => none
        | fuel' + 1 =>
          if hk : k < linesArr.size then
            if (trimStr linesArr[k]).isEmpty then findNextNonEmpty (k + 1) fuel'
            else some k
          else none
      let consumed? := match findNextNonEmpty (i + 1) (linesArr.size - i + 1) with
        | some nextIdx => tryConsumeJsonBlock st1 turnId linesArr lineOffsets normArr nextIdx lineStartOffset false
        | none => none
      match consumed? with
      | some (st2, consumedTo) => (st2, consumedTo + 1)
      | none =>
        let st2 := { st1 with
          tokensRev := .proseLine line :: st1.tokensRev
          recentProseRev := line :: st1.recentProseRev }
        (st2, i + 1)
    else
      let bareJson? :=
        if workTrimmed.startsWith "[" || workTrimmed.startsWith "{" then
          tryConsumeJsonBlock st1 turnId linesArr lineOffsets normArr i lineStartOffset true
        else none
      match bareJson? with
      | some (st2, consumedTo) => (st2, consumedTo + 1)
      | none =>
        match matchXmlSingle workLine "EXECUTE" with
        | some (rawAttrs, inner) =>
          let attrs := parseExecuteTagAttrs rawAttrs
          (emitXmlToken st1 turnId .execute attrs.timeout attrs.lang "" "" [inner] line, i + 1)
        | none =>
          match matchXmlWriteSingle workLine with
          | some (wpath, inner) =>
            (emitXmlToken st1 turnId .write "10s" none "" wpath [inner] line, i + 1)
          | none =>
            match matchXmlOpenLine workLine "EXECUTE" with
            | some rawAttrs =>
              let attrs := parseExecuteTagAttrs rawAttrs
              ({ st1 with mode := .xml .execute attrs.timeout attrs.lang "" lineStartOffset [] false none }, i + 1)
            | none =>
              match matchXmlSingle workLine "CodeBlock" with
              | some (rawAttrs, inner) =>
                let attrs := parseCodeBlockTagAttrs rawAttrs
                (emitCodeBlockTagToken st1 turnId attrs.lang attrs.path [inner] true line, i + 1)
              | none =>
                match matchXmlOpenLine workLine "CodeBlock" with
                | some rawAttrs =>
                  let attrs := parseCodeBlockTagAttrs rawAttrs
                  ({ st1 with mode := .codeblock attrs.lang attrs.path lineStartOffset [] }, i + 1)
                | none =>
                  match matchXmlWriteOpen workLine with
                  | some wpath =>
                    ({ st1 with mode := .xml .write "10s" none wpath lineStartOffset [] false none }, i + 1)
                  | none =>
                    match parseDirectiveLine workTrimmed with
                    | some dir =>
                      let st2 := { st1 with
                        tokensRev := .directive dir workLine :: st1.tokensRev
                        recentProseRev := workLine :: st1.recentProseRev }
                      (st2, i + 1)
                    | none =>
                      let st2 := { st1 with
                        tokensRev := .proseLine line :: st1.tokensRev
                        recentProseRev := line :: st1.recentProseRev }
                      (st2, i + 1)

def scanResponseTokens (rawText : String) (turnId : String := "seg") : List ResponseToken :=
  if rawText.isEmpty then []
  else
    let normalized := normalizeNewlines rawText
    let normArr := normalized.toList.toArray
    let lines := splitLines normalized
    let linesArr := lines.toArray
    let lineOffsets := computeLineOffsets lines

    let rec loop (i fuel : Nat) (st : ScanState) : ScanState :=
      match fuel with
      | 0 => st
      | fuel' + 1 =>
        if hi : i < linesArr.size then
          let line := linesArr[i]
          let trimmed := trimStr line
          match st.mode with
          | .fence fenceLang startOffset linesRev =>
            if isClosingFenceLine trimmed then
              let rawEnd := lineOffsets[i]! + line.length
              let rawBlock := sliceChars normArr startOffset rawEnd
              let bodyLines := linesRev.reverse
              let st' := match tryEmitFencedXmlExecute st turnId fenceLang bodyLines rawBlock with
                | some emitted => { emitted with mode := .top }
                | none =>
                  let code := joinWith "\n" bodyLines
                  let detectedPath :=
                    match extractPathFromLines st.recentProseRev.reverse with
                    | some p => some p
                    | none => detectCommentPath code
                  let tok : ResponseToken := .codeBlock
                    s!"{turnId}_c_{st.blockIdx}"
                    .fenced
                    fenceLang
                    code
                    true
                    rawBlock
                    detectedPath
                  { st with
                    tokensRev := tok :: st.tokensRev
                    recentProseRev := []
                    mode := .top
                    blockIdx := st.blockIdx + 1 }
              loop (i + 1) fuel' st'
            else
              loop (i + 1) fuel' { st with mode := .fence fenceLang startOffset (line :: linesRev) }

          | .xml tag timeout explicitLang writePath startOffset bodyRev inBodyFence tentativeClose =>
            if (trimLeftStr line).startsWith "```" then
              loop (i + 1) fuel' { st with
                mode := .xml tag timeout explicitLang writePath startOffset (line :: bodyRev) (!inBodyFence) tentativeClose }
            else if !inBodyFence then
              let closeTag := match tag with | .execute => "EXECUTE" | .write => "WRITE"
              let escClosed :=
                if st.escapeDepth > 0 then
                  match stripEscapeCloseSuffix? line with
                  | some beforeEsc => isXmlCloseLine beforeEsc closeTag
                  | none => false
                else false
              if escClosed || isXmlCloseLine line closeTag then
                let rawEnd := lineOffsets[i]! + line.length
                let st1 := emitXmlToken st turnId tag timeout explicitLang "" writePath bodyRev.reverse (sliceChars normArr startOffset rawEnd)
                let st2 := { st1 with
                  mode := .top
                  escapeDepth := if escClosed then st1.escapeDepth - 1 else st1.escapeDepth }
                loop (i + 1) fuel' st2
              else
                let inlineEsc? :=
                  if st.escapeDepth > 0 then
                    match stripEscapeCloseSuffix? line with
                    | some beforeEsc => matchXmlInlineClose beforeEsc closeTag
                    | none => none
                  else none
                let inline? := match inlineEsc? with
                  | some l => some (l, true)
                  | none => (matchXmlInlineClose line closeTag).map (·, false)
                match inline?, tentativeClose with
                | some (lead, usedEsc), none =>
                  let snap : InlineCloseSnap := {
                    bodyLen := bodyRev.length
                    lineIdx := i
                    lead := lead
                    closedEscape := usedEsc }
                  loop (i + 1) fuel' { st with
                    mode := .xml tag timeout explicitLang writePath startOffset (line :: bodyRev) false (some snap) }
                | _, _ =>
                  let maybeOpenLine :=
                    if st.escapeDepth > 0 then
                      match matchEscapeOpenPrefix? line with
                      | some rest => rest
                      | none => line
                    else line
                  if (matchXmlOpenLine maybeOpenLine "EXECUTE").isSome || (matchXmlWriteOpen maybeOpenLine).isSome then
                    match tentativeClose with
                    | some snap =>
                      let bodyFwd := bodyRev.reverse
                      let trimmedBody := bodyFwd.take snap.bodyLen
                      let finalizedBody := if snap.lead.isEmpty then trimmedBody else trimmedBody ++ [snap.lead]
                      let closeLine := linesArr[snap.lineIdx]!
                      let rawEnd := lineOffsets[snap.lineIdx]! + closeLine.length
                      let st1 := emitXmlToken st turnId tag timeout explicitLang "" writePath finalizedBody (sliceChars normArr startOffset rawEnd)
                      let st2 := { st1 with
                        mode := .top
                        escapeDepth := if snap.closedEscape && st1.escapeDepth > 0 then st1.escapeDepth - 1 else st1.escapeDepth }
                      loop (snap.lineIdx + 1) fuel' st2
                    | none =>
                      let st1 := bodyRev.reverse.foldl (fun acc b =>
                        { acc with
                          tokensRev := .proseLine b :: acc.tokensRev
                          recentProseRev := b :: acc.recentProseRev }
                      ) { st with mode := .top }
                      let (st2, nextIdx) := stepTopLine st1 turnId linesArr lineOffsets normArr i
                      loop nextIdx fuel' st2
                  else
                    loop (i + 1) fuel' { st with
                      mode := .xml tag timeout explicitLang writePath startOffset (line :: bodyRev) false tentativeClose }
            else
              loop (i + 1) fuel' { st with
                mode := .xml tag timeout explicitLang writePath startOffset (line :: bodyRev) true tentativeClose }

          | .codeblock language path startOffset bodyRev =>
            let escClosed :=
              if st.escapeDepth > 0 then
                match stripEscapeCloseSuffix? line with
                | some beforeEsc => isXmlCloseLine beforeEsc "CodeBlock"
                | none => false
              else false
            if escClosed || isXmlCloseLine line "CodeBlock" then
              let rawEnd := lineOffsets[i]! + line.length
              let st1 := emitCodeBlockTagToken st turnId language path bodyRev.reverse true (sliceChars normArr startOffset rawEnd)
              let st2 := { st1 with
                mode := .top
                escapeDepth := if escClosed then st1.escapeDepth - 1 else st1.escapeDepth }
              loop (i + 1) fuel' st2
            else
              loop (i + 1) fuel' { st with mode := .codeblock language path startOffset (line :: bodyRev) }

          | .top =>
            let (st', nextIdx) := stepTopLine st turnId linesArr lineOffsets normArr i
            loop nextIdx fuel' st'
        else st

    let endState := loop 0 (linesArr.size * 2 + 10) {}
    let finalState := match endState.mode with
      | .codeblock language path startOffset bodyRev =>
        emitCodeBlockTagToken endState turnId language path bodyRev.reverse false (sliceChars normArr startOffset normArr.size)
      | .fence fenceLang startOffset linesRev =>
        let code := joinWith "\n" linesRev.reverse
        let detectedPath :=
          match extractPathFromLines endState.recentProseRev.reverse with
          | some p => some p
          | none => detectCommentPath code
        let tok : ResponseToken := .codeBlock
          s!"{turnId}_c_{endState.blockIdx}"
          .fenced
          fenceLang
          code
          false
          (sliceChars normArr startOffset normArr.size)
          detectedPath
        { endState with
          tokensRev := tok :: endState.tokensRev
          blockIdx := endState.blockIdx + 1 }
      | .xml tag timeout explicitLang writePath startOffset bodyRev _ tentativeClose =>
        match tentativeClose with
        | some snap =>
          let bodyFwd := bodyRev.reverse
          let trimmedBody := bodyFwd.take snap.bodyLen
          let finalizedBody := if snap.lead.isEmpty then trimmedBody else trimmedBody ++ [snap.lead]
          let closeLine := linesArr[snap.lineIdx]!
          let rawEnd := lineOffsets[snap.lineIdx]! + closeLine.length
          let st1 := emitXmlToken endState turnId tag timeout explicitLang "" writePath finalizedBody (sliceChars normArr startOffset rawEnd)
          let st2 := { st1 with
            escapeDepth := if snap.closedEscape && st1.escapeDepth > 0 then st1.escapeDepth - 1 else st1.escapeDepth }
          let trailingIdxs := List.range (linesArr.size - (snap.lineIdx + 1))
          trailingIdxs.foldl (fun acc off =>
            let trailing := linesArr[snap.lineIdx + 1 + off]!
            if acc.escapeDepth > 0 && isEscapeCloseOnly trailing then
              { acc with escapeDepth := acc.escapeDepth - 1 }
            else
              match parseDirectiveLine (trimStr trailing) with
              | some d => { acc with tokensRev := .directive d trailing :: acc.tokensRev }
              | none => { acc with tokensRev := .proseLine trailing :: acc.tokensRev }
          ) st2
        | none =>
          bodyRev.reverse.foldl (fun acc b =>
            { acc with tokensRev := .proseLine b :: acc.tokensRev }
          ) endState
      | .top => endState

    finalState.tokensRev.reverse

def tokensToResponseSegments (tokens : List ResponseToken) : List ResponseSegment :=
  let flushProse (proseRev : List String) (acc : List ResponseSegment) : List ResponseSegment :=
    let text := trimStr (joinWith "\n" proseRev.reverse)
    if text.isEmpty then acc else .prose text :: acc
  let (segsRev, proseRev) := tokens.foldl (fun (acc : List ResponseSegment × List String) tok =>
    let (segs, pRev) := acc
    match tok with
    | .proseLine text => (segs, text :: pRev)
    | .directive _ rawLine => (segs, rawLine :: pRev)
    | .codeBlock _ _ lang code closed _ detectedPath =>
      let segs1 := flushProse pRev segs
      (.code lang code closed detectedPath :: segs1, [])
    | .xmlCommand _ kind lang code _ path _ =>
      let segs1 := flushProse pRev segs
      let dp := if kind == .write then some path else none
      (.code lang code true dp :: segs1, [])
  ) ([], [])
  (flushProse proseRev segsRev).reverse

def scanResponseBlocks (rawText : String) (turnId : String := "seg") : List ResponseSegment :=
  tokensToResponseSegments (scanResponseTokens rawText turnId)

end LeanServerParserModel
