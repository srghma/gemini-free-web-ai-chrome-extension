module

public import AiResponseParser.PlanWithoutErrors

@[expose] public section

namespace AiResponseParser

inductive LoopAutodetectionPrevRunData where
  | prevRunHadOnlyErrorsOrWasEmpty
  | prevRunHadCommands (commands : PlanWithoutErrors)
  deriving BEq, Inhabited

def LoopAutodetectionPrevRunData.ofPlan (plan : Plan) : LoopAutodetectionPrevRunData :=
  match PlanWithoutErrors.ofPlan? plan with
  | none => .prevRunHadOnlyErrorsOrWasEmpty
  | some set => .prevRunHadCommands set

end AiResponseParser
