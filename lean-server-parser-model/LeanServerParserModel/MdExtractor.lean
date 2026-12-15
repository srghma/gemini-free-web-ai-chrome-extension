import NonEmpty.String.Basic
import LeanServerParserModel.Types
import LeanServerParserModel.TypesToString
import LeanServerParserModel.LexerTypes
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

open NonEmpty.String

private def isCleanTrimChar (c : Char) : Bool :=
  isWsChar c || c == '`' || c == '*' || c == ':' || c == '#'

def cleanToken (raw : String) : String :=
  let cs := raw.toList.dropWhile isCleanTrimChar
  String.ofList (cs.reverse.dropWhile isCleanTrimChar).reverse

private def isValidPathEnd (c : Char) : Bool :=
  isAsciiAlnum c || c == '_' || c == '-' || c == '[' || c == ']'

def isLooksLikePath (candidate : String) : Bool :=
  if candidate.isEmpty then false
  else if candidate.toList.any isWsChar then false
  else if candidate == "." || candidate == ".." then false
  else if !(candidate.contains '.' || candidate.contains '/') then false
  else if startsWithCI candidate "http://" || startsWithCI candidate "https://" then false
  else
    match candidate.toList.reverse with
    | last :: _ => isValidPathEnd last
    | [] => false

def matchFileBanner (line : String) : Option String :=
  let cs := line.toList
  let eqs := cs.takeWhile (· == '=')
  if eqs.length < 3 then none
  else
    let afterEq := (cs.drop eqs.length).dropWhile isSpaceOrTab
    if startsWithChars afterEq "FILE:".toList then
      let rest := (afterEq.drop 5).dropWhile isSpaceOrTab
      let pathChars := rest.takeWhile (fun c => !isWsChar c && c != '=')
      if pathChars.isEmpty then none else some (String.ofList pathChars)
    else none

def matchWriteDirective (line : String) : Option String :=
  let t := trimRightStr line
  match stripPrefixCI? t "WRITE" with
  | none => none
  | some afterWrite =>
    let cs := afterWrite.toList
    match cs with
    | c :: _ =>
      if !isSpaceOrTab c then none
      else
        let rest1 := trimLeftStr afterWrite
        let rest2 :=
          if startsWithCI rest1 "TO" then
            match (rest1.toList.drop 2) with
            | c2 :: _ => if isSpaceOrTab c2 then trimLeftStr (String.ofList (rest1.toList.drop 2)) else rest1
            | [] => rest1
          else rest1
        let candidate := stripMatchingQuotesOrBackticks rest2
        if candidate.isEmpty || candidate.toList.any (fun ch => isWsChar ch || ch == '\'' || ch == '"' || ch == '`') then
          none
        else if isLooksLikePath candidate || candidate.contains '/' || candidate.contains '.' then
          some candidate
        else none
    | [] => none

private def findBacktickedGo (cs : List Char) : Option String :=
  match cs with
  | [] => none
  | '`' :: rest =>
    let inner := rest.takeWhile (· != '`')
    let after := rest.dropWhile (· != '`')
    match hafter : after with
    | '`' :: afterRest =>
      if inner.isEmpty then
        have h1 : after.length ≤ rest.length := length_dropWhile_le _ _
        have h2 : afterRest.length + 1 = after.length := by simp [hafter]
        have hdec : afterRest.length < ('`' :: rest).length := by simp only [List.length_cons]; omega
        findBacktickedGo afterRest
      else some (String.ofList inner)
    | _ => none
  | _ :: rest => findBacktickedGo rest
termination_by cs.length
decreasing_by
  · exact hdec
  · simp only [List.length_cons]; omega

private def findBackticked (line : String) : Option String :=
  findBacktickedGo line.toList

private def stripNumberPrefix (s : String) : String :=
  let cs := s.toList
  let digits := cs.takeWhile isAsciiDigit
  if digits.isEmpty then s
  else
    match cs.drop digits.length with
    | '.' :: c :: rest => if isWsChar c then String.ofList (rest.dropWhile isWsChar) else s
    | ')' :: c :: rest => if isWsChar c then String.ofList (rest.dropWhile isWsChar) else s
    | _ => s

def matchHeadingPath (line : String) : Option String :=
  let cs := line.toList
  let hashes := cs.takeWhile (· == '#')
  if hashes.isEmpty || hashes.length > 6 then none
  else
    match cs.drop hashes.length with
    | c :: rest =>
      if !isSpaceOrTab c then none
      else
        let afterHashes := String.ofList (rest.dropWhile isSpaceOrTab)
        match findBackticked line with
        | some bt =>
          let cand := trimStr bt
          if isLooksLikePath cand then some cand else
            let stripped := trimStr (stripNumberPrefix afterHashes)
            let firstTok := cleanToken (String.ofList (stripped.toList.takeWhile (fun ch => !isWsChar ch)))
            if isLooksLikePath firstTok then some firstTok else none
        | none =>
          let stripped := trimStr (stripNumberPrefix afterHashes)
          let firstTok := cleanToken (String.ofList (stripped.toList.takeWhile (fun ch => !isWsChar ch)))
          if isLooksLikePath firstTok then some firstTok else none
    | [] => none

private def stripTrailingColons (s : String) : String :=
  String.ofList ((s.toList.reverse.dropWhile (· == ':')).reverse)

private def stripBoldWrapper (s : String) : String :=
  if s.startsWith "**" && s.endsWith "**" && s.length >= 4 then
    trimStr (String.ofList ((s.toList.drop 2).take (s.length - 4)))
  else s

private def stripBacktickWrapper (s : String) : String :=
  if s.startsWith "`" && s.endsWith "`" && s.length >= 2 then
    let inner := String.ofList ((s.toList.drop 1).take (s.length - 2))
    if !inner.contains '`' then trimStr inner else s
  else s

def matchListOrLabelPath (line : String) : Option String :=
  let s0 := trimStr line
  let cs0 := s0.toList
  let s1 :=
    match cs0 with
    | '-' :: c :: rest | '*' :: c :: rest | '+' :: c :: rest =>
      if isWsChar c then trimStr (String.ofList rest) else s0
    | _ => trimStr (stripNumberPrefix s0)
  let s2 :=
    match stripPrefixCI? s1 "file:" with
    | some after => trimStr after
    | none => s1
  let s3 := trimStr (stripTrailingColons s2)
  let s4 := stripBoldWrapper s3
  let s5 := trimStr (stripTrailingColons s4)
  let s6 := stripBacktickWrapper s5
  if isLooksLikePath s6 then some s6 else none

private def matchProsePath (trimmed : String) : Option String :=
  if trimmed.isEmpty then none
  else match matchFileBanner trimmed with
  | some p => some p
  | none => match matchWriteDirective trimmed with
  | some p => some p
  | none => match matchHeadingPath trimmed with
  | some p => some p
  | none => matchListOrLabelPath trimmed

def extractPathFromLines (lines : List String) : Option String :=
  lines.foldl (fun acc rawLine =>
    match matchProsePath (trimStr rawLine) with
    | some found => some found
    | none => acc
  ) none

def parseMarkdownFilesFromTokens (tokens : List ResponseToken) : List FileBlock :=
  let (filesRev, _) := tokens.foldl (fun (acc : List FileBlock × Option String) tok =>
    let (files, pendingPath) := acc
    match tok with
    | .proseLine text =>
      match matchProsePath (trimStr text) with
      | some found => (files, some found)
      | none => (files, pendingPath)
    | .directive dir _ =>
      match dir with
      | .ignorePrev =>
        let files' := if !files.isEmpty && pendingPath.isNone then files.drop 1 else files
        (files', none)
      | .write p =>
        let valid :=
          if isLooksLikePath p || p.contains '/' || p.contains '.' then some p else none
        (files, valid)
      | _ => (files, pendingPath)
    | .codeBlock _ src lang code closed _ _ =>
      if src == .fenced && closed then
        let files' :=
          match pendingPath >>= ValidFilePath.fromString?, NonEmptyString.fromString? code with
          | some vp, some contentNes =>
            { index := files.length, path := vp, content := contentNes, language := CodeLanguage.ofString lang } :: files
          | _, _ => files
        (files', none)
      else (files, pendingPath)
    | .xmlCommand _ kind lang code _ path closed _ =>
      if kind == .write && closed then
        match ValidFilePath.fromString? path, NonEmptyString.fromString? code with
        | some vp, some contentNes =>
          let fb : FileBlock := { index := files.length, path := vp, content := contentNes, language := CodeLanguage.ofString lang }
          (fb :: files, none)
        | _, _ => (files, pendingPath)
      else (files, pendingPath)
  ) ([], none)
  filesRev.reverse

end LeanServerParserModel
