module

-- ==== FILE: backend/AiResponseParser/MdExtractor/Extract.lean ====
public import AiResponseParser.StringUtils
public import AiResponseParser.MdExtractor.PathHeuristics
public import AiResponseParser.MdExtractor.MatchDirectives

@[expose] public section

namespace AiResponseParser

private def stripCommentPrefix? (line : String.Slice) : Option String.Slice :=
  if let some r := line.dropPrefix? "//" then some r
  else if let some r := line.dropPrefix? "#" then some r
  else if let some r := line.dropPrefix? "--" then some r
  else if let some r := line.dropPrefix? ";" then some r
  else line.dropPrefix? "%"

def detectCommentPathSlice (code : String.Slice) : Option String.Slice :=
  let firstLine : String.Slice := Id.run do
    for l in code.lines do
      return l.trimAscii
    return "".toSlice
  if firstLine.isEmpty then none
  else
    let stripped :=
      match stripCommentPrefix? firstLine with
      | some r => r.trimAscii
      | none => firstLine
    match matchFileBannerSlice stripped with
    | some b => some b
    | none => match matchWriteDirectiveSlice stripped with
    | some w => some w
    | none =>
      if stripped == firstLine then none
      else
        let r2 := match stripPrefixCI? stripped "file:".toSlice with
          | some after => after.trimAsciiStart
          | none => stripped
        let cand := r2.trimAscii
        if !cand.isEmpty && !cand.any Char.isWhitespace &&
           (cand.contains '.' || cand.contains '/') &&
           !(startsWithCI cand "http://".toSlice || startsWithCI cand "https://".toSlice) then
          some cand
        else none

private def matchProsePathSlice (trimmed : String.Slice) : Option String.Slice :=
  if trimmed.isEmpty then none
  else match matchFileBannerSlice trimmed with
  | some p => some p
  | none => match matchWriteDirectiveSlice trimmed with
  | some p => some p
  | none => match matchHeadingPathSlice trimmed with
  | some p => some p
  | none => matchListOrLabelPathSlice trimmed

def extractPathFromTextSlice (text : String.Slice) : Option String.Slice := Id.run do
  let mut acc : Option String.Slice := none
  for rawLine in text.lines do
    if let some found := matchProsePathSlice rawLine.trimAscii then
      acc := some found
  return acc

def extractPathFromLines {C : Type} [ForIn Id C String.Slice] (lines : C) : Option String.Slice := Id.run do
  let mut acc : Option String.Slice := none
  for rawLine in lines do
    if let some found := matchProsePathSlice rawLine.trimAscii then
      acc := some found
  return acc

end AiResponseParser
