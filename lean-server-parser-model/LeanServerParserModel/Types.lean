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
  | bun
  | node
  deriving Repr, BEq, Inhabited

/-- Typed language tag for code blocks (never raw untyped `String`). -/
inductive CodeLanguage where
  | exec (lang : ExecLang)
  | json
  | markdown
  | xml
  | html
  | text
  | toolCalls
  | unknown
  | other (name : NonEmptyString)
  deriving Repr, BEq, Inhabited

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

/-- Base executable or file-mutating command. -/
inductive Command where
  | execute
      (language : ExecLang)
      (code : NonEmptyString)
      (timeout : ValidMinutesDuration := ValidMinutesDuration.default1h)
  | write
      (path : ValidFilePath)
      (code : NonEmptyString)
      (language : CodeLanguage := .text)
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
      (language : CodeLanguage)
      (code : NonEmptyString)
      (detectedPath : Option ValidFilePath := none)
  | command (cmd : Command)
  | toolCalls (commands : NonEmptyList (Sum ToolCommand UnsupportedToolCommand))
  | ignorePrev
  deriving Repr, BEq

/-- Faulty segment inside an AI response (reported back to AI without losing valid segments). -/
inductive ErroredSegment where
  | unterminatedFence (fenceLang : CodeLanguage) (partialCode : String)
  | unterminatedCodeBlock (language : CodeLanguage) (partialCode : String)
  | unterminatedXmlTag (tag : NonEmptyString) (partialCode : String)
  | emptyCodeBlock (language : CodeLanguage)
  | emptyToolCalls
  | invalidCommand (reason : NonEmptyString) (raw : NonEmptyString)
  deriving Repr, BEq

/-- Top-level parse result: `[]` denotes empty input; each entry is valid or errored. -/
abbrev ParseResult := List (Except ErroredSegment Segment)

/-- Derived file block projection for markdown/write extraction. -/
structure FileBlock where
  index : Nat
  path : ValidFilePath
  content : NonEmptyString
  language : CodeLanguage
  deriving Repr, BEq

end LeanServerParserModel
