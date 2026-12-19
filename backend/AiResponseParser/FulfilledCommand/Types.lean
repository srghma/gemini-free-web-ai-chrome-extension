module

public import AiResponseParser.ValidFilePath

@[expose] public section

namespace AiResponseParser

inductive ExecuteOutcome where
  | ok (output : String)
  | failed (exitCode : UInt32) (output : String)
  | timedOut (output : String)
  | cancelled (output : String)
  | skipped
  deriving BEq, Hashable

inductive WriteOutcome where
  | ok (message : String)
  | failed (error : String)
  | timedOut (output : String)
  | cancelled
  | skipped
  deriving BEq, Hashable

inductive CdOutcome where
  | ok (resolvedPath : System.FilePath)
  | failed (error : String)
  | timedOut (output : String)
  | cancelled
  | skipped
  deriving BEq, Hashable

inductive DeleteOutcome where
  | ok (message : String)
  | failed (error : String)
  | timedOut (output : String)
  | cancelled
  | skipped
  deriving BEq, Hashable

inductive FulfilledCommand where
  | executeResult (outcome : ExecuteOutcome)
  | writeResult (path : ValidFilePath) (outcome : WriteOutcome)
  | cdResult (path : ValidFilePath) (outcome : CdOutcome)
  | deleteResult (path : ValidFilePath) (outcome : DeleteOutcome)
  deriving BEq, Hashable

end AiResponseParser
