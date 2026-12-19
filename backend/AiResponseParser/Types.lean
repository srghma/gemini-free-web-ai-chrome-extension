module

public import NonEmpty.StringSlice.Basic
public import NonEmpty.ListCorrectByConstruction.Basic
public import Lean.Data.Json
public import AiResponseParser.ValidMinutesDuration
public import AiResponseParser.AilibCommand
public import AiResponseParser.KnownCodeLanguages.Types

@[expose] public section

namespace AiResponseParser

open NonEmpty.StringSlice
open NonEmpty.ListCorrectByConstruction
open KnownCodeLanguages

/-- Supported execution languages. -/
inductive MaybeLang where
  | known (lang : KnownCodeLang)
  | unknownOrEmpty (lang : String.Slice) -- TODO: ascii without spaces. can be empty String
  deriving BEq, Hashable, Inhabited

/-- Typed JSON path segment for pointing to faulty tool calls / arguments. -/
inductive JsonPathSegment where
  | key (name : NonEmptyStringSlice)
  | index (idx : Nat)
  deriving BEq, DecidableEq

abbrev JsonPath := List JsonPathSegment

/-- Typed reason why a tool call entry could not be mapped. -/
inductive UnsupportedToolReason where
  | unknownTool (name : NonEmptyStringSlice)
  | missingArgument (arg : NonEmptyStringSlice)
  | invalidArgument (arg : NonEmptyStringSlice) (expected : NonEmptyStringSlice)
  | invalidFilePath (raw : String.Slice)
  | emptyCode
  | malformedArguments
  deriving BEq

/-- Unsupported or invalid tool call entry with typed path, name, and reason. -/
structure UnsupportedToolCommand where
  path : JsonPath
  name : String.Slice
  reason : UnsupportedToolReason
  deriving BEq

-- TODO: move out
/-- Extracted tool call before command mapping (holds parsed `Lean.Json` directly). -/
structure ExtractedToolCall where
  name : String.Slice
  args : Lean.Json
  basePath : JsonPath := []
  deriving BEq

/-- Base executable or file-mutating command. -/
inductive Command where
  | execute
      (language : ExecutableByServerCodeLang) -- only known languages are allowed
      (code : NonEmptyStringSlice)
      (timeout : ValidMinutesDuration)
  | write
      (path : ValidFilePath)
      (code : NonEmptyStringSlice)
      (language : MaybeLang)
  | cd (path : ValidFilePath)
  | delete (path : ValidFilePath)
  deriving BEq, Hashable

/-- Command inside a `tool_calls` segment (core command or native `ailib` command). -/
inductive ToolCommand where
  | core (cmd : Command)
  | ailib (cmd : AilibCommand)
  deriving BEq, Hashable

local instance {ε : Type _} {α : Type _} [BEq ε] [BEq α] : BEq (Except ε α) where
  beq
    | .ok a, .ok b => a == b
    | .error e1, .error e2 => e1 == e2
    | _, _ => false

/-- Canonical parsed segment of an AI response. -/
inductive Segment where
  | markdown (text : NonEmptyStringSlice)
  | code
      -- used only for highlighting, but ui should also add "Run" button if lang was detected by parser as executable, but should never run in "Run N Cmd(s)" mode
      (language : MaybeLang)
      (code : NonEmptyStringSlice)
      -- the .code are ``` blocks which usually would be in .markdown, but didnt have e.g. EXECUTE before them
      (detectedPath : Option ValidFilePath := none)
  | command (cmd : Command)
  | toolCalls (commands : NonEmptyList (Except UnsupportedToolCommand ToolCommand))
  | ignorePrev
  deriving BEq

inductive UnterminatedXmlTagOfCommand where
| execute
    (language : MaybeLang) -- only known languages are allowed
    (partialCode : String.Slice)
    (timeout : Except ValidMinutesDuration String.Slice)
| write
    (path : Except String.Slice ValidFilePath)
    (partialCode : String.Slice)
    (language : MaybeLang)
| cd (path : Except String.Slice ValidFilePath)
| delete (path : Except String.Slice ValidFilePath)
deriving BEq

/-- Faulty segment inside an AI response (reported back to AI without losing valid segments). -/
inductive ErroredSegment where
  | unterminatedFence (fenceLang : MaybeLang) (partialCode : String.Slice)
  | unterminatedCodeBlock (language : MaybeLang) (partialCode : String.Slice)
  | unterminatedXmlTagOfCommand (partialCommand : UnterminatedXmlTagOfCommand)
  | emptyCodeBlock (language : MaybeLang)
  | emptyToolCalls
  | invalidCommand (reason : NonEmptyStringSlice) (raw : NonEmptyStringSlice)
  deriving BEq

/-- Top-level parse result: `[]` denotes empty input; each entry is valid or errored. -/
abbrev ParseResult := List (Except ErroredSegment Segment)

end AiResponseParser
