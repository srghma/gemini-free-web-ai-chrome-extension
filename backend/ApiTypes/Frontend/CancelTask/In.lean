module

public import TsJsonCodecExtra

@[expose] public section

namespace ApiTypes.Frontend.CancelTask

open TsJsonCodecExtra

def relFile_ApiTypes_Frontend_CancelTask_In := "frontend/cancel_task/in.ts"

structure CancelTaskIn where
  taskId : Option Nat := none
  blockId : Option String := none
  deriving Repr, BEq, Inhabited

def cancelTaskInNamed : TsNamedCodec CancelTaskIn :=
  named relFile_ApiTypes_Frontend_CancelTask_In "CancelTaskIn" <|
    object "CancelTaskIn" <|
      CancelTaskIn.mk
        <$> (·.taskId) ~: propOptional "taskId" nat
        <*> (·.blockId) ~: propOptional "blockId" string

def inDecls : List TsDecl := [cancelTaskInNamed.decl]

end ApiTypes.Frontend.CancelTask
