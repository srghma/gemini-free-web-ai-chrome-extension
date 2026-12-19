module

public import AiResponseParser.FulfilledToolCommand.Types

@[expose] public section

namespace AiResponseParser

def FulfilledCommand.fromCommandAndResult (cmd : Command) (outcome : ExecuteOutcome)
    (newCwd? : Option System.FilePath := none) : FulfilledCommand :=
  match cmd with
  | .execute .. => .executeResult outcome
  | .write path .. =>
    .writeResult path <| match outcome with
      | .ok msg => .ok msg
      | .failed _ err => .failed err
      | .timedOut output => .timedOut output
      | .cancelled _ => .cancelled
      | .skipped => .skipped
  | .cd path =>
    .cdResult path <| match outcome with
      | .ok _ => .ok (newCwd?.getD path.path)
      | .failed _ err => .failed err
      | .timedOut output => .timedOut output
      | .cancelled _ => .cancelled
      | .skipped => .skipped
  | .delete path =>
    .deleteResult path <| match outcome with
      | .ok msg => .ok msg
      | .failed _ err => .failed err
      | .timedOut output => .timedOut output
      | .cancelled _ => .cancelled
      | .skipped => .skipped

def FulfilledToolCommand.fromCommandAndResult (tc : ToolCommand) (outcome : ExecuteOutcome)
    (newCwd? : Option System.FilePath := none) : FulfilledToolCommand :=
  match tc with
  | .core cmd => .core (FulfilledCommand.fromCommandAndResult cmd outcome newCwd?)
  | .ailib cmd => .ailib (FulfilledAilibCommand.fromCommandAndOutcome cmd outcome)

end AiResponseParser
