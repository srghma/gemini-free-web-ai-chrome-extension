module

public import AiResponseParser.Types
public import AiResponseParser.FulfilledCommand
public import AiResponseParser.FulfilledAilibCommand

@[expose] public section

namespace AiResponseParser

inductive FulfilledToolCommand where
  | core (cmd : FulfilledCommand)
  | ailib (cmd : FulfilledAilibCommand)
  deriving BEq, Hashable

end AiResponseParser
