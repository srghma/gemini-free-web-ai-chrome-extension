module

public import AiResponseParser.Plan
public import AiResponseParser.FulfilledToolCommand
public import NonEmpty.String.Basic
public import NonEmpty.ListCorrectByConstruction.Basic

@[expose] public section

namespace AiResponseParser

open NonEmpty.ListCorrectByConstruction

local instance {ε : Type _} {α : Type _} [BEq ε] [BEq α] : BEq (Except ε α) where
  beq
    | .ok a, .ok b => a == b
    | .error e1, .error e2 => e1 == e2
    | _, _ => false

inductive FulfilledCommandsFromSegment where
  | command (cmd : FulfilledCommand)
  | toolCalls (commands : NonEmptyList (Except UnsupportedToolCommand FulfilledToolCommand))
  deriving BEq

abbrev FulfilledPlan := NonEmptyList (Except ErroredSegment FulfilledCommandsFromSegment)

end AiResponseParser
