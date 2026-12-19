module

public import AiResponseParser.Types

@[expose] public section

namespace AiResponseParser

open NonEmpty.ListCorrectByConstruction

local instance {ε : Type _} {α : Type _} [BEq ε] [BEq α] : BEq (Except ε α) where
  beq
    | .ok a, .ok b => a == b
    | .error e1, .error e2 => e1 == e2
    | _, _ => false

inductive OnlyCommandsFromSegment where
  | command (cmd : Command)
  | toolCalls (commands : NonEmptyList (Except UnsupportedToolCommand ToolCommand))
  deriving BEq

abbrev Plan := List (Except ErroredSegment OnlyCommandsFromSegment)

end AiResponseParser
