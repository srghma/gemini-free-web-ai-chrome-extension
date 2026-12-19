module

public import AiResponseParser.FulfilledPlan.Types

@[expose] public section

namespace AiResponseParser

open NonEmpty.ListCorrectByConstruction

def FulfilledPlan.ofPlanAndResults (plan : Plan)
    (results : Array FulfilledToolCommand) : Option FulfilledPlan := Id.run do
  let mut itemsRev : List (Except ErroredSegment FulfilledCommandsFromSegment) := []
  let mut resultIndex := 0
  for item in plan do
    match item with
    | .error err => itemsRev := .error err :: itemsRev
    | .ok (.command _) =>
      match results[resultIndex]? with
      | some (FulfilledToolCommand.core fulfilled) =>
        itemsRev := .ok (.command fulfilled) :: itemsRev
        resultIndex := resultIndex + 1
      | _ => return none
    | .ok (.toolCalls commands) =>
      let mut fulfilledRev : List (Except UnsupportedToolCommand FulfilledToolCommand) := []
      for entry in commands.toList do
        match entry with
        | .error err => fulfilledRev := .error err :: fulfilledRev
        | .ok expected =>
          let some actual := results[resultIndex]? | return none
          let shapeMatches := match expected, actual with
            | .core _, FulfilledToolCommand.core _ => true
            | .ailib _, FulfilledToolCommand.ailib _ => true
            | _, _ => false
          if !shapeMatches then return none
          fulfilledRev := .ok actual :: fulfilledRev
          resultIndex := resultIndex + 1
      let fulfilledList := fulfilledRev.reverse
      let some head := fulfilledList.head? | return none
      itemsRev := .ok (.toolCalls ⟨head, fulfilledList.drop 1⟩) :: itemsRev
  if resultIndex != results.size then return none
  match itemsRev.reverse with
  | [] => return none
  | head :: tail => return some ⟨head, tail⟩

end AiResponseParser
