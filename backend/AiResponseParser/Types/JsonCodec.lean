module

public import Lean.Data.Json
public import Codec
public import JsonCodec
public import NonEmptyExtra
public import AiResponseParser.KnownCodeLanguages.JsonCodec
public import AiResponseParser.ValidFilePath.JsonCodec
public import AiResponseParser.ValidMinutesDuration.JsonCodec
public import AiResponseParser.AilibCommand.JsonCodec
public import AiResponseParser.Types

@[expose] public section

namespace AiResponseParser

open NonEmptyExtra
open JsonCodec

def maybeLangCodec : JsonCodec.JsonCodec MaybeLang :=
  sumCodec "MaybeLang" MaybeLang
    | .known => knownCodeLangCodec
    | .unknownOrEmpty => stringSliceCodec

def jsonPathSegmentCodec : JsonCodec.JsonCodec JsonPathSegment :=
  sumCodec "JsonPathSegment" JsonPathSegment
    | .key => nonEmptyStringSliceCodec
    | .index => nat

def jsonPathCodec : JsonCodec.JsonCodec JsonPath :=
  list jsonPathSegmentCodec

def unsupportedToolReasonCodec : JsonCodec.JsonCodec UnsupportedToolReason :=
  sumCodec "UnsupportedToolReason" UnsupportedToolReason
    | .unknownTool => nonEmptyStringSliceCodec
    | .missingArgument => nonEmptyStringSliceCodec
    | .invalidArgument => {
        prop "arg" nonEmptyStringSliceCodec,
        prop "expected" nonEmptyStringSliceCodec
      }
    | .invalidFilePath => stringSliceCodec
    | .emptyCode
    | .malformedArguments

def unsupportedToolCommandCodec : JsonCodec.JsonCodec UnsupportedToolCommand :=
  object "UnsupportedToolCommand" <|
    UnsupportedToolCommand.mk
      <$> (·.path) ~ prop "path" jsonPathCodec
      <*> (·.name) ~ prop "name" stringSliceCodec
      <*> (·.reason) ~ prop "reason" unsupportedToolReasonCodec

def extractedToolCallFullCodec : JsonCodec.JsonCodec ExtractedToolCall :=
  object "ExtractedToolCall" <|
    ExtractedToolCall.mk
      <$> (·.name) ~ prop "name" stringSliceCodec
      <*> (·.args) ~ prop "arguments" json
      <*> (·.basePath) ~ propDefault "basePath" [] jsonPathCodec

def commandCodec : JsonCodec.JsonCodec Command :=
  sumCodec "Command" Command
    | .execute => {
        prop "language" executableLangCodec,
        prop "code" nonEmptyStringSliceCodec,
        prop "timeout" validMinutesDurationCodec
      }
    | .write => {
        prop "path" validFilePathCodec,
        prop "code" nonEmptyStringSliceCodec,
        prop "language" maybeLangCodec
      }
    | .cd => validFilePathCodec
    | .delete => validFilePathCodec

def toolCommandCodec : JsonCodec.JsonCodec ToolCommand :=
  sumCodec "ToolCommand" ToolCommand
    | .core => commandCodec
    | .ailib => ailibCommandCodec

def unterminatedXmlTagOfCommandCodec : JsonCodec.JsonCodec UnterminatedXmlTagOfCommand :=
  let timeoutCodec := Compat.exceptCodec validMinutesDurationCodec stringSliceCodec
  let pathCodec := Compat.exceptCodec stringSliceCodec validFilePathCodec
  sumCodec "UnterminatedXmlTagOfCommand" UnterminatedXmlTagOfCommand
    | .execute => {
        prop "language" maybeLangCodec,
        prop "partialCode" stringSliceCodec,
        prop "timeout" timeoutCodec
      }
    | .write => {
        prop "path" pathCodec,
        prop "partialCode" stringSliceCodec,
        prop "language" maybeLangCodec
      }
    | .cd => pathCodec
    | .delete => pathCodec

def segmentCodec : JsonCodec.JsonCodec Segment :=
  let toolCallsCodec :=
    nonEmptyListCodec (Compat.exceptCodec unsupportedToolCommandCodec toolCommandCodec)
  sumCodec "Segment" Segment
    | .markdown => nonEmptyStringSliceCodec
    | .code => {
        prop "language" maybeLangCodec,
        prop "code" nonEmptyStringSliceCodec,
        propOptional "detectedPath" validFilePathCodec
      }
    | .command => commandCodec
    | .toolCalls => toolCallsCodec
    | .ignorePrev

def erroredSegmentCodec : JsonCodec.JsonCodec ErroredSegment :=
  sumCodec "ErroredSegment" ErroredSegment
    | .unterminatedFence => {
        prop "fenceLang" maybeLangCodec,
        prop "partialCode" stringSliceCodec
      }
    | .unterminatedCodeBlock => {
        prop "language" maybeLangCodec,
        prop "partialCode" stringSliceCodec
      }
    | .unterminatedXmlTagOfCommand => unterminatedXmlTagOfCommandCodec
    | .emptyCodeBlock => maybeLangCodec
    | .emptyToolCalls
    | .invalidCommand => {
        prop "reason" nonEmptyStringSliceCodec,
        prop "raw" nonEmptyStringSliceCodec
      }

def parseResultCodec : JsonCodec.JsonCodec ParseResult :=
  list (Compat.exceptCodec erroredSegmentCodec segmentCodec)

end AiResponseParser
