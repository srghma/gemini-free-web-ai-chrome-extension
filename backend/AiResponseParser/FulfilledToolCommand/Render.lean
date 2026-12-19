module

public import AiResponseParser.FulfilledToolCommand.Types

@[expose] public section

namespace AiResponseParser

def FulfilledToolCommand.render : FulfilledToolCommand → String
  | .core cmd => cmd.render
  | .ailib cmd => cmd.render

end AiResponseParser
