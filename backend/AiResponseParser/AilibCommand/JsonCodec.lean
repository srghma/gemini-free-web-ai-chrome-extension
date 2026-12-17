module

public import Lean.Data.Json
public import Codec
public import JsonCodec
public import NonEmptyExtra
public import AiResponseParser.AilibCommand
public import AiResponseParser.ValidFilePath.JsonCodec

@[expose] public section

namespace AiResponseParser

open NonEmptyExtra
open JsonCodec

def ailibCommandCodec : JsonCodec.JsonCodec AilibCommand :=
  sumCodec "AilibCommand" AilibCommand
    | .showLines => {
        prop "path" validFilePathCodec,
        prop "fromLine" nat,
        prop "toLine" nat,
        propDefault "numbered" false boolean
      }
    | .showMatch => {
        prop "path" validFilePathCodec,
        prop "pattern" nonEmptyStringCodec,
        propDefault "before" 2 nat,
        propDefault "after" 10 nat,
        propDefault "regex" false boolean,
        propDefault "numbered" false boolean
      }
    | .findLines => {
        prop "path" validFilePathCodec,
        prop "pattern" nonEmptyStringCodec,
        propDefault "regex" false boolean
      }
    | .findLine => {
        prop "path" validFilePathCodec,
        prop "pattern" nonEmptyStringCodec,
        propDefault "regex" false boolean,
        propDefault "unique" true boolean
      }
    | .replaceLines => {
        prop "path" validFilePathCodec,
        prop "fromLine" nat,
        prop "toLine" nat,
        prop "newText" string,
        propOptional "expectStart" string,
        propOptional "expectEnd" string
      }
    | .removeLines => {
        prop "path" validFilePathCodec,
        prop "fromLine" nat,
        prop "toLine" nat,
        propOptional "expectStart" string,
        propOptional "expectEnd" string
      }
    | .rm => validFilePathCodec
    | .replaceBetween => {
        prop "path" validFilePathCodec,
        prop "startAnchor" nonEmptyStringCodec,
        prop "endAnchor" nonEmptyStringCodec,
        prop "newText" string,
        propDefault "inclusive" true boolean
      }
    | .replaceText => {
        prop "path" validFilePathCodec,
        prop "old" nonEmptyStringCodec,
        prop "new" string,
        propDefault "count" 1 nat
      }
    | .ensureText => {
        prop "path" validFilePathCodec,
        prop "old" nonEmptyStringCodec,
        prop "new" string,
        propDefault "count" 1 nat
      }
    | .replaceRegex => {
        prop "path" validFilePathCodec,
        prop "pattern" nonEmptyStringCodec,
        prop "repl" string,
        propDefault "count" 1 nat
      }
    | .insertBefore => {
        prop "path" validFilePathCodec,
        prop "anchor" nonEmptyStringCodec,
        prop "text" nonEmptyStringCodec
      }
    | .insertAfter => {
        prop "path" validFilePathCodec,
        prop "anchor" nonEmptyStringCodec,
        prop "text" nonEmptyStringCodec
      }
    | .writeNewFile => {
        prop "path" validFilePathCodec,
        prop "content" string,
        propDefault "skipIfExists" false boolean
      }
    | .run => {
        prop "cmd" nonEmptyStringCodec,
        propDefault "timeoutSec" 300 nat,
        propDefault "tail" 30 nat,
        propDefault "check" false boolean,
        propDefault "stripAnsi" true boolean,
        propDefault "quiet" false boolean
      }
    | .git => {
        prop "args" (list string),
        propDefault "tail" 30 nat,
        propDefault "check" false boolean,
        propOptional "rtk" boolean,
        propDefault "quiet" false boolean
      }
    | .gitBranch
    | .gitRev => nonEmptyStringCodec
    | .gitIsClean
    | .gitIsAncestor => {
        prop "ancestor" nonEmptyStringCodec,
        prop "descendant" nonEmptyStringCodec
      }
    | .rg => {
        prop "args" (list string),
        propDefault "tail" 30 nat,
        propDefault "check" false boolean
      }
    | .fd => {
        prop "args" (list string),
        propDefault "tail" 30 nat,
        propDefault "check" false boolean
      }
    | .gh => {
        prop "args" (list string),
        propDefault "tail" 30 nat,
        propDefault "check" false boolean,
        propOptional "rtk" boolean,
        propDefault "jsonOut" false boolean
      }
    | .cargoTest => {
        propDefault "packages" [] (list string),
        propDefault "extra" [] (list string)
      }
    | .cargoBuild => {
        propDefault "release" true boolean,
        propDefault "packages" [] (list string),
        propDefault "extra" [] (list string)
      }
    | .cargoCheck => {
        propDefault "packages" [] (list string),
        propDefault "extra" [] (list string)
      }
    | .cargoClippy => {
        propDefault "packages" [] (list string),
        propDefault "extra" [] (list string)
      }
    | .rustfmtCheck => list validFilePathCodec
    | .patchelfGui => validFilePathCodec
    | .leanBeamEnsure => {
        prop "root" validFilePathCodec,
        propDefault "timeoutSec" 15 nat
      }
    | .leanBeamStop => validFilePathCodec
    | .leanBeam => {
        prop "args" (list string),
        prop "root" validFilePathCodec,
        propDefault "tail" 40 nat,
        propDefault "check" false boolean
      }
    | .leanLsp => {
        propOptional "tool" nonEmptyStringCodec,
        propOptional "argumentsJson" string,
        prop "root" validFilePathCodec,
        propDefault "timeoutSec" 60 nat
      }
    | .groqChat => {
        prop "prompt" nonEmptyStringCodec,
        propOptional "model" nonEmptyStringCodec,
        propDefault "maxTokens" 4096 nat
      }
    | .groqAgent => {
        prop "task" nonEmptyStringCodec,
        propOptional "model" nonEmptyStringCodec,
        propOptional "cwd" validFilePathCodec,
        propDefault "maxSteps" 20 nat,
        propDefault "commandTimeoutSec" 300 nat
      }

end AiResponseParser
