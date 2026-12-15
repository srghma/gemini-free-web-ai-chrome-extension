import Lean.Data.Json
import NonEmpty.String.Basic
import NonEmpty.ListCorrectByConstruction.Basic
import LeanServerParserModel.ValidMinutesDuration
import LeanServerParserModel.ValidFilePath
import LeanServerParserModel.AilibCommand

namespace LeanServerParserModel

open NonEmpty.String
open NonEmpty.ListCorrectByConstruction

/-- Supported execution languages. -/
inductive ExecLang where
  | python
  | bash
  | bun -- code block that will activate this mode is `js` or `ts` or `bun` (because bun preffered)
  | node -- code block that will activate this mode is only `node` (thought node can run `js` and `ts` too)
  deriving Repr, BEq, Inhabited

abbrev NonExecLang := String -- TODO: ascii without spaces. can be empty String

-- used only for highlighting, but ui should also add "Run" button if lang was detected by parser as executable, but should never run in "Run N Cmd(s)" mode
abbrev MaybeExecLang := Sum ExecLang NonExecLang

/-- Typed JSON path segment for pointing to faulty tool calls / arguments. -/
inductive JsonPathSegment where
  | key (name : NonEmptyString)
  | index (idx : Nat)
  deriving Repr, BEq, DecidableEq

abbrev JsonPath := List JsonPathSegment

/-- Typed reason why a tool call entry could not be mapped. -/
inductive UnsupportedToolReason where
  | unknownTool (name : NonEmptyString)
  | missingArgument (arg : NonEmptyString)
  | invalidArgument (arg : NonEmptyString) (expected : NonEmptyString)
  | invalidFilePath (raw : String)
  | emptyCode
  | malformedArguments
  deriving Repr, BEq

/-- Unsupported or invalid tool call entry with typed path, name, and reason. -/
structure UnsupportedToolCommand where
  path : JsonPath
  name : Option NonEmptyString
  reason : UnsupportedToolReason
  deriving Repr, BEq

/-- Extracted tool call before command mapping (holds parsed `Lean.Json` directly). -/
structure ExtractedToolCall where
  name : String
  args : Lean.Json
  basePath : JsonPath := []
  deriving BEq

/-- Base executable or file-mutating command. -/
inductive Command where
  | execute
      (language : ExecLang) -- only known languages are allowed
      (code : NonEmptyString)
      (timeout : ValidMinutesDuration)
  | write
      (path : ValidFilePath)
      (code : NonEmptyString)
      (language : MaybeExecLang)
  | cd (path : ValidFilePath)
  | delete (path : ValidFilePath)
  deriving Repr, BEq

/-- Command inside a `tool_calls` segment (core command or native `ailib` command). -/
inductive ToolCommand where
  | core (cmd : Command)
  | ailib (cmd : AilibCommand)
  deriving Repr, BEq

/-- Canonical parsed segment of an AI response. -/
inductive Segment where
  | markdown (text : NonEmptyString)
  | code
      (language : MaybeExecLang)
      (code : NonEmptyString)
      (detectedPath : Option ValidFilePath := none)
  | command (cmd : Command)
  | toolCalls (commands : NonEmptyList (Sum ToolCommand UnsupportedToolCommand))
  | ignorePrev
  deriving Repr, BEq

/-- Faulty segment inside an AI response (reported back to AI without losing valid segments). -/
inductive ErroredSegment where
  | unterminatedFence (fenceLang : MaybeExecLang) (partialCode : String)
  | unterminatedCodeBlock (language : MaybeExecLang) (partialCode : String)
  | unterminatedXmlTag (tag : NonEmptyString) (partialCode : String)
  | emptyCodeBlock (language : MaybeExecLang)
  | emptyToolCalls
  | invalidCommand (reason : NonEmptyString) (raw : NonEmptyString)
  deriving Repr, BEq

/-- Top-level parse result: `[]` denotes empty input; each entry is valid or errored. -/
abbrev ParseResult := List (Except ErroredSegment Segment)

--- TODO: why this is here? seems like something for internal logic? move?
/-- Derived file block projection for markdown/write extraction. -/
structure FileBlock where
  index : Nat
  path : ValidFilePath
  content : NonEmptyString
  language : MaybeExecLang
  deriving Repr, BEq

end LeanServerParserModel
