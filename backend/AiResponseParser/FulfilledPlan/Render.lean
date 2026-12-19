module

public import AiResponseParser.FulfilledPlan.Types
public import AiResponseParser.Types.ToString

@[expose] public section

namespace AiResponseParser

open NonEmpty.String

def formatUnsupportedToolError (err : UnsupportedToolCommand) : String :=
  if err.name.isEmpty && err.path.isEmpty then
    "Malformed tool_calls JSON at $; the call was preserved and not executed."
  else
    s!"Unsupported tool call at {err.path} ({err.reason}): {err.name.copy}"

def FulfilledPlan.render (defaultTimeout : ValidMinutesDuration) (fp : FulfilledPlan) : Option NonEmptyString :=
  let parts : List String := fp.toList.flatMap fun
    | .error err => [s!"Tool call parse error: {formatErroredSegment defaultTimeout err}"]
    | .ok (.command fc) => [fc.render]
    | .ok (.toolCalls cmds) =>
      cmds.toList.map fun
        | .ok ftc => ftc.render
        | .error err => formatUnsupportedToolError err
  let nonEmpty := parts.filterMap fun p =>
    let t := p.trimAscii.copy
    if t.isEmpty then none else some t
  let joined := (String.intercalate "\n\n" nonEmpty).trimAscii.copy
  NonEmptyString.fromString? joined

end AiResponseParser
