module

public import NonEmpty.HashSetCorrectByConstruction
public import AiResponseParser.Plan

@[expose] public section

namespace AiResponseParser

open NonEmpty.HashSetCorrectByConstruction

inductive PlanWithoutErrors_OnlyCommandsFromSegment where
  | command (cmd : Command)
  | toolCalls (commands : NonEmptyHashSet ToolCommand)
  deriving BEq, Hashable

abbrev PlanWithoutErrors := NonEmptyHashSet PlanWithoutErrors_OnlyCommandsFromSegment

end AiResponseParser
