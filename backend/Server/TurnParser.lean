module

public import AiResponseParser
public import Common.CommandExec
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Frontend.ApplyExtract.In

@[expose] public section

namespace Server

open AiResponseParser
open AiResponseParser.KnownCodeLanguages
open ApiTypes.Common.Turn
open ApiTypes.Frontend.ApplyExtract

/-- Reconstruct full markdown text of a turn from `chatContent` and `codeBlocks`. -/
def turnFullMarkdown (turn : ExtractedTurn) : String :=
  match turn.chatContent with
  | some c =>
    let trimmed := c.trimAscii.copy
    if !trimmed.isEmpty then c
    else
      String.intercalate "\n\n" (turn.codeBlocks.toList.map fun cb =>
        s!"```{cb.language}\n{cb.code}\n```")
  | none =>
    String.intercalate "\n\n" (turn.codeBlocks.toList.map fun cb =>
      s!"```{cb.language}\n{cb.code}\n```")

def maybeLangTag : MaybeLang → String
  | .known k => k.toFenceTag
  | .unknownOrEmpty s => s.toString

def maybeExecLangTag : MaybeLang → Option String
  | .known (.executable e) => some e.toFenceTag
  | _ => none

def commandToSegment (id : String) (cmd : Command) : ParsedTurnSegmentDto :=
  match cmd with
  | .execute execLang codeNes _ =>
    { id := id
      kind := .command
      text := codeNes.toString
      language := execLang.toFenceTag
      execLang := some execLang.toFenceTag
      isBatchExecutable := true }
  | .write path codeNes lang =>
    { id := id
      kind := .command
      text := codeNes.toString
      language := maybeLangTag lang
      detectedPath := some path.toString
      isBatchExecutable := true }
  | .cd path =>
    { id := id
      kind := .command
      text := path.toString
      language := "cd"
      detectedPath := some path.toString
      isBatchExecutable := true }
  | .delete path =>
    { id := id
      kind := .command
      text := path.toString
      language := "delete"
      detectedPath := some path.toString
      isBatchExecutable := true }

def isWriteToolCommand : ToolCommand → Option ApplyExtractFileInput
  | .core (.write path code _) => some { relativePath := path.toString, content := code.toString }
  | .ailib (.writeNewFile path content _) => some { relativePath := path.toString, content := content }
  | _ => none

/-- Parse an `ExtractedTurn` into server-computed `ParsedTurnDto` using `AiResponseParser`. -/
def parseTurnToDto (defaultTimeout : ValidMinutesDuration) (turn : ExtractedTurn) : ParsedTurnDto :=
  let res := AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn)
  Id.run do
    let mut segments : Array ParsedTurnSegmentDto := #[]
    let mut batchCount : Nat := 0
    let mut fileCount : Nat := 0
    let mut idx : Nat := 0
    for segRes in res do
      let segId := s!"{turn.id}_seg_{idx}"
      idx := idx + 1
      match segRes with
      | .ok (.markdown text) =>
        segments := segments.push {
          id := segId
          kind := .prose
          text := text.toString
        }
      | .ok (.code lang codeNes detectedPath?) =>
        if detectedPath?.isSome then
          fileCount := fileCount + 1
        segments := segments.push {
          id := segId
          kind := .code
          text := codeNes.toString
          language := maybeLangTag lang
          detectedPath := detectedPath?.map (·.toString)
          execLang := maybeExecLangTag lang
          isBatchExecutable := false
        }
      | .ok (.command cmd) =>
        batchCount := batchCount + 1
        if let .write _ _ _ := cmd then
          fileCount := fileCount + 1
        segments := segments.push (commandToSegment segId cmd)
      | .ok (.toolCalls cmds) =>
        let validCmds := cmds.toList.filterMap (fun x => match x with | .ok tc => some tc | .error _ => none)
        let validCount := validCmds.length
        batchCount := batchCount + validCount
        for tc in validCmds do
          if (isWriteToolCommand tc).isSome then
            fileCount := fileCount + 1
        let summaryText := AiResponseParser.formatToolEntriesLines defaultTimeout cmds
        segments := segments.push {
          id := segId
          kind := .toolCalls
          text := summaryText
          language := "tool_calls"
          toolCommandCount := validCount
          isBatchExecutable := validCount > 0
        }
      | .ok .ignorePrev =>
        segments := segments.push {
          id := segId
          kind := .ignorePrev
          text := ""
        }
      | .error _ =>
        segments := segments.push {
          id := segId
          kind := .prose
          text := "[parse error]"
        }
    return {
      turnId := turn.id
      segments := segments
      batchCommandCount := batchCount
      extractableFileCount := fileCount
    }

/-- Extract typed `ToolCommand`s for a specific parsed segment ID (`"{turn.id}_seg_{idx}"`) without re-parsing display text. -/
def extractTurnSegmentCommands (defaultTimeout : ValidMinutesDuration)
    (turn : ExtractedTurn) (segmentId : String) : Option (Array ToolCommand) :=
  let res := AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn)
  Id.run do
    let mut idx : Nat := 0
    for segRes in res do
      let segId := s!"{turn.id}_seg_{idx}"
      idx := idx + 1
      if segId == segmentId then
        match segRes with
        | .ok (.command cmd) => return some #[.core cmd]
        | .ok (.toolCalls cmds) =>
          let validCmds := cmds.toList.filterMap (fun x => match x with | .ok tc => some tc | .error _ => none)
          return some validCmds.toArray
        | .ok (.code (.known (.executable execLang)) codeNes _) =>
          return some #[.core (.execute execLang codeNes defaultTimeout)]
        | _ => return some #[]
    return none

/-- Extract writable file items from a turn for `planExtract`. -/
def extractTurnFilesForPlan (defaultTimeout : ValidMinutesDuration) (turn : ExtractedTurn) : Array ApplyExtractFileInput :=
  let res := AiResponseParser.parseResponseWithDefault defaultTimeout (turnFullMarkdown turn)
  res.foldl (fun acc segRes =>
    match segRes with
    | .ok (.code _ codeNes (some path)) =>
      acc.push { relativePath := path.toString, content := codeNes.toString }
    | .ok (.command (.write path codeNes _)) =>
      acc.push { relativePath := path.toString, content := codeNes.toString }
    | .ok (.toolCalls cmds) =>
      cmds.toList.foldl (fun acc2 item =>
        match item with
        | .ok tc =>
          match isWriteToolCommand tc with
          | some f => acc2.push f
          | none => acc2
        | .error _ => acc2) acc
    | _ => acc) #[]

end Server
