module

public import AiResponseParser.PlanWithoutErrors.Types

@[expose] public section

namespace AiResponseParser

open NonEmpty.HashSetCorrectByConstruction

def PlanWithoutErrors.ofPlan? (plan : Plan) : Option PlanWithoutErrors :=
  let items : List PlanWithoutErrors_OnlyCommandsFromSegment := plan.filterMap fun
    | .error _ => none
    | .ok (.command cmd) => some (.command cmd)
    | .ok (.toolCalls cmds) =>
      let valid := cmds.toList.filterMap fun
        | .ok tc => some tc
        | .error _ => none
      (NonEmptyHashSet.ofList? valid).map .toolCalls
  NonEmptyHashSet.ofList? items

end AiResponseParser
