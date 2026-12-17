module

public import Lean.Data.Json
public import NonEmpty.StringSlice.Basic
public import NonEmpty.ListCorrectByConstruction.Basic
public import JsonCodec
public import AiResponseParser.Types
public import AiResponseParser.ToolsCodec

@[expose] public section

namespace AiResponseParser

open Lean
open NonEmpty.StringSlice
open NonEmpty.ListCorrectByConstruction
open JsonCodec

private def nesSlice (s : String) (h : s.toSlice.isEmpty = false := by decide) :
    NonEmptyStringSlice :=
  ⟨s.toSlice, h⟩

private def argsPath (base : JsonPath) : JsonPath :=
  base ++ [.key (nesSlice "arguments")]

private def extractUnexpectedStr : JsonDecodeError → String.Slice
  | .unexpectedValue (.str s) => s.toSlice
  | .named _ inner => extractUnexpectedStr inner
  | _ => "".toSlice

private def decodeErrToUnsupported
    (base : JsonPath) (rawName : String.Slice) (err : JsonDecodeError) :
    UnsupportedToolCommand :=
  let rec go (curPath : JsonPath) (lastKey : Option NonEmptyStringSlice) :
      JsonDecodeError → UnsupportedToolCommand
    | .typeMismatch "Object" =>
      if lastKey.isNone then
        { path := curPath, name := rawName, reason := .malformedArguments }
      else
        let arg := lastKey.getD (nesSlice "arguments")
        { path := curPath, name := rawName, reason := .invalidArgument arg (nesSlice "Object") }
    | .atKey k .missingValue =>
      let kNes := (NonEmptyStringSlice.fromString? k).getD (nesSlice "argument")
      { path := curPath, name := rawName, reason := .missingArgument kNes }
    | .atKey k inner =>
      let nextPath := match NonEmptyStringSlice.fromString? k with
        | some kNes => curPath ++ [.key kNes]
        | none => curPath
      let nextKey := NonEmptyStringSlice.fromString? k <|> lastKey
      go nextPath nextKey inner
    | .atIndex idx inner =>
      go (curPath ++ [.index idx]) lastKey inner
    | .named "EmptyCode" _ =>
      { path := curPath, name := rawName, reason := .emptyCode }
    | .named "InvalidFilePath" inner =>
      { path := curPath, name := rawName, reason := .invalidFilePath (extractUnexpectedStr inner) }
    | .named "InvalidTimeout" _ =>
      let arg := lastKey.getD (nesSlice "timeout")
      { path := curPath, name := rawName
        reason := .invalidArgument arg (nesSlice "duration between 1m and 1440m") }
    | .named _ inner =>
      go curPath lastKey inner
    | .typeMismatch expected =>
      let arg := lastKey.getD (nesSlice "arguments")
      let exp := (NonEmptyStringSlice.fromString? expected).getD (nesSlice "valid value")
      { path := curPath, name := rawName, reason := .invalidArgument arg exp }
    | .unexpectedValue _ =>
      let arg := lastKey.getD (nesSlice "arguments")
      { path := curPath, name := rawName, reason := .invalidArgument arg (nesSlice "valid value") }
    | .missingValue =>
      let arg := lastKey.getD (nesSlice "arguments")
      { path := curPath, name := rawName, reason := .missingArgument arg }
  go (argsPath base) none err

def toolCallToEntry (call : ExtractedToolCall) : Except UnsupportedToolCommand ToolCommand :=
  let rawName := call.name.trimAscii
  let base := call.basePath
  match NonEmptyStringSlice.fromSlice? rawName with
  | none =>
    .error { path := base, name := rawName, reason := .missingArgument (nesSlice "name") }
  | some nameNes =>
    match JsonCodec.jobject.decode call.args with
    | .error err =>
      .error (decodeErrToUnsupported base rawName err)
    | .ok argsObj =>
      match ToolsCodec.toolRegistry.get? rawName.copy.toLower with
      | none =>
        .error { path := base, name := rawName, reason := .unknownTool nameNes }
      | some decoder =>
        match decoder argsObj with
        | .ok cmd => .ok cmd
        | .error err => .error (decodeErrToUnsupported base rawName err)

def toolCallsToEntries (calls : List ExtractedToolCall) :
    Option (NonEmptyList (Except UnsupportedToolCommand ToolCommand)) :=
  match calls.map toolCallToEntry with
  | [] => none
  | x :: xs => some ⟨x, xs⟩

end AiResponseParser
