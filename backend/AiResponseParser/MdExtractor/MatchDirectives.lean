module

-- ==== FILE: backend/AiResponseParser/MdExtractor/MatchDirectives.lean ====
public import AiResponseParser.StringUtils
public import AiResponseParser.MdExtractor.PathHeuristics

@[expose] public section

namespace AiResponseParser

def matchFileBannerSlice (line : String.Slice) : Option String.Slice :=
  match line.dropPrefix? "===" with
  | none => none
  | some afterThree =>
    let afterEq := (afterThree.dropWhile (· == '=')).dropWhile isSpaceOrTab
    match afterEq.dropPrefix? "FILE:" with
    | none => none
    | some afterFile =>
      let rest := afterFile.dropWhile isSpaceOrTab
      let pathSlice := rest.takeWhile (fun (c : Char) => !c.isWhitespace && c != '=')
      if pathSlice.isEmpty then none else some pathSlice

def matchWriteDirectiveSlice (line : String.Slice) : Option String.Slice :=
  let t := line.trimAsciiEnd
  match stripPrefixCI? t "WRITE".toSlice with
  | none => none
  | some afterWrite =>
    match afterWrite.front? with
    | none => none
    | some c =>
      if !isSpaceOrTab c then none
      else
        let rest1 := afterWrite.trimAsciiStart
        let rest2 :=
          match stripPrefixCI? rest1 "TO".toSlice with
          | some afterTo =>
            match afterTo.front? with
            | some c2 => if isSpaceOrTab c2 then afterTo.trimAsciiStart else rest1
            | none => rest1
          | none => rest1
        let candidate := stripMatchingQuotesOrBackticks rest2
        if candidate.isEmpty || candidate.any (fun (ch : Char) => ch.isWhitespace || (ch matches '\'' | '"' | '`')) then
          none
        else if isLooksLikePathSlice candidate || candidate.contains '/' || candidate.contains '.' then
          some candidate
        else none

def matchHeadingPathSlice (line : String.Slice) : Option String.Slice :=
  let afterHashes0 := line.dropWhile (· == '#')
  let hashCount := line.utf8ByteSize - afterHashes0.utf8ByteSize
  if hashCount == 0 || hashCount > 6 then none
  else
    match afterHashes0.front? with
    | none => none
    | some c =>
      if !isSpaceOrTab c then none
      else
        let afterHashes := afterHashes0.dropWhile isSpaceOrTab
        let fallback : Option String.Slice :=
          let stripped := (stripNumberPrefixSlice afterHashes).trimAscii
          let firstTok := cleanTokenSlice (stripped.takeWhile (fun (ch : Char) => !ch.isWhitespace))
          if isLooksLikePathSlice firstTok then some firstTok else none
        match findBacktickedSlice line with
        | some bt =>
          let cand := bt.trimAscii
          if isLooksLikePathSlice cand then some cand else fallback
        | none => fallback

def matchListOrLabelPathSlice (line : String.Slice) : Option String.Slice :=
  let s0 := line.trimAscii
  let s1 :=
    match s0.front? with
    | some '-' | some '*' | some '+' =>
      let afterBullet := s0.drop 1
      match afterBullet.front? with
      | some c => if c.isWhitespace then afterBullet.trimAscii else s0
      | none => s0
    | _ => (stripNumberPrefixSlice s0).trimAscii
  let s2 :=
    match stripPrefixCI? s1 "file:".toSlice with
    | some after => after.trimAscii
    | none => s1
  let s3 := (stripTrailingColonsSlice s2).trimAscii
  let s4 := stripBoldWrapperSlice s3
  let s5 := (stripTrailingColonsSlice s4).trimAscii
  let s6 := stripBacktickWrapperSlice s5
  if isLooksLikePathSlice s6 then some s6 else none

end AiResponseParser
