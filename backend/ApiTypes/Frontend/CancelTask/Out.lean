module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.CancelTask

open TsJsonCodecExtra

private def relFile := "frontend/cancel_task/out.ts"

structure CancelTaskOut where
  ok : Bool
  cancelledTaskId : Option Nat := none
  deriving Repr, BEq, Inhabited

def cancelTaskOutNamed : TsNamedCodec CancelTaskOut :=
  named relFile "CancelTaskOut" <|
    object "CancelTaskOut" <|
      CancelTaskOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.cancelledTaskId) ~: propOptional "cancelledTaskId" nat

def outDecls : List TsDecl := [cancelTaskOutNamed.decl]

end ApiTypes.Frontend.CancelTask
