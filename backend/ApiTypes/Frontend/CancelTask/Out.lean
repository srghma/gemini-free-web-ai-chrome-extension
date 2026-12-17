module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.CancelTask

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_CancelTask_Out := "frontend/cancel_task/out.ts"

structure CancelTaskOut where
  ok : Bool
  cancelledTaskId : Option Nat := none
  deriving Repr, BEq, Inhabited

def cancelTaskOutNamed : TsNamedCodec CancelTaskOut :=
  named relFile_ApiTypes_Frontend_CancelTask_Out "CancelTaskOut" <|
    object "CancelTaskOut" <|
      CancelTaskOut.mk
        <$> (·.ok) ~: prop "ok" boolean
        <*> (·.cancelledTaskId) ~: propOptional "cancelledTaskId" nat

def outDecls : List TsDecl := [cancelTaskOutNamed.decl]

end ApiTypes.Frontend.CancelTask
