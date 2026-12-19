module

public import AiResponseParser.FulfilledPlan.Types

@[expose] public section

namespace AiResponseParser

open NonEmpty.ListCorrectByConstruction

def Except.mapM {m : Type _ → Type _} [Monad m] {ε α β : Type _}
    (f : α → m β) : Except ε α → m (Except ε β)
  | .error err => pure (.error err)
  | .ok val => .ok <$> f val

def consumeNextM {α β : Type} (xs : Array α) (f : α → Option β) : StateT Nat Option β := do
  let idx ← get
  let x ← xs[idx]?
  let y ← f x
  set (idx + 1)
  pure y

def runConsumingAll {α β : Type} (xs : Array α) (act : StateT Nat Option β) : Option β := do
  let (val, idx) ← act.run 0
  if idx == xs.size then some val else none

def FulfilledPlan.ofPlanAndResults (plan : Plan)
    (results : Array FulfilledToolCommand) : Option FulfilledPlan :=
  runConsumingAll results do
    let items : List (Except ErroredSegment FulfilledCommandsFromSegment) ←
      plan.mapM (Except.mapM fun
        | .command _ =>
          .command <$> consumeNextM results fun
            | .core fulfilled => some fulfilled
            | _ => none
        | .toolCalls commands =>
          .toolCalls <$> commands.mapM (Except.mapM fun expected =>
            consumeNextM results fun actual =>
              match expected, actual with
              | .core _, .core _
              | .ailib _, .ailib _ => some actual
              | _, _ => none))
    NonEmptyList.fromList? items

end AiResponseParser
