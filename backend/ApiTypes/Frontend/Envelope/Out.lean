module

public import TsJsonCodecExtra
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.ListDirs.Out
public import ApiTypes.Frontend.SetCwd.Out
public import ApiTypes.Frontend.PlanExtract.Out
public import ApiTypes.Frontend.ApplyExtract.Out
public import ApiTypes.Frontend.ExportTab.Out

@[expose] public section

namespace ApiTypes.Frontend.Envelope

open TsJsonCodecExtra
open ApiTypes.Frontend.GetState
open ApiTypes.Frontend.ListDirs
open ApiTypes.Frontend.SetCwd
open ApiTypes.Frontend.PlanExtract
open ApiTypes.Frontend.ApplyExtract
open ApiTypes.Frontend.ExportTab

def relOutFile := "frontend/envelope/out.ts"

structure ChatRemovedDto where
  tabId : String
  deriving Repr, BEq, Inhabited

structure TaskUpdatedDto where
  currentTask : Option ActiveTaskDto := none
  queueDepth : Nat
  tasksCompleted : Nat
  tasksFailed : Nat
  runningBlockIds : Array String
  deriving Repr, BEq, Inhabited

def chatRemovedDtoNamed : TsNamedCodec ChatRemovedDto :=
  named relOutFile "ChatRemovedDto" <|
    object "ChatRemovedDto" <|
      ChatRemovedDto.mk
        <$> (·.tabId) ~: prop "tabId" string

def taskUpdatedDtoNamed : TsNamedCodec TaskUpdatedDto :=
  named relOutFile "TaskUpdatedDto" <|
    object "TaskUpdatedDto" <|
      TaskUpdatedDto.mk
        <$> (·.currentTask) ~: prop "currentTask" (nullable activeTaskDtoNamed.codec)
        <*> (·.queueDepth) ~: prop "queueDepth" nat
        <*> (·.tasksCompleted) ~: prop "tasksCompleted" nat
        <*> (·.tasksFailed) ~: prop "tasksFailed" nat
        <*> (·.runningBlockIds) ~: prop "runningBlockIds" (array string)

inductive FrontendWsOut where
  | chatsStateSnapshot (value : GetStateOut)
  | chatCreated (value : TabSessionDto)
  | chatUpdated (value : TabSessionDto)
  | chatRemoved (value : ChatRemovedDto)
  | settingsUpdated (value : ServerConfigDto)
  | taskUpdated (value : TaskUpdatedDto)
  | logAppended (value : LogEntryDto)
  | codeResultUpdated (value : CodeBlockResultDto)
  | dirsResult (value : ListDirsOut)
  | cwdResult (value : SetCwdOut)
  | extractPlan (value : PlanExtractOut)
  | extractApplied (value : ApplyExtractOut)
  | exportTabResult (value : ExportTabOut)
  deriving Inhabited

def frontendWsOutNamed : TsNamedCodec FrontendWsOut :=
  named relOutFile "FrontendWsOut" <|
    tsSumCodec "FrontendWsOut" FrontendWsOut
      | .chatsStateSnapshot => getStateOutNamed.codec
      | .chatCreated => tabSessionDtoNamed.codec
      | .chatUpdated => tabSessionDtoNamed.codec
      | .chatRemoved => chatRemovedDtoNamed.codec
      | .settingsUpdated => serverConfigDtoNamed.codec
      | .taskUpdated => taskUpdatedDtoNamed.codec
      | .logAppended => logEntryDtoNamed.codec
      | .codeResultUpdated => codeBlockResultDtoNamed.codec
      | .dirsResult => listDirsOutNamed.codec
      | .cwdResult => setCwdOutNamed.codec
      | .extractPlan => planExtractOutNamed.codec
      | .extractApplied => applyExtractOutNamed.codec
      | .exportTabResult => exportTabOutNamed.codec

def outDecls : List TsDecl := [
  chatRemovedDtoNamed.decl,
  taskUpdatedDtoNamed.decl,
  frontendWsOutNamed.decl
]

end ApiTypes.Frontend.Envelope
