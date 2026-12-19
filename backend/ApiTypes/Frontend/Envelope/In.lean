module

public import TsJsonCodecExtra
public import ApiTypes.Frontend.SetCwd.In
public import ApiTypes.Frontend.SetAutoExecute.In
public import ApiTypes.Frontend.ExecuteBlock.In
public import ApiTypes.Frontend.WriteBlock.In
public import ApiTypes.Frontend.RunTurnCommands.In
public import ApiTypes.Frontend.EditTurn.In
public import ApiTypes.Frontend.SelectVariant.In
public import ApiTypes.Frontend.SubmitPrompt.In
public import ApiTypes.Frontend.ExportTab.In
public import ApiTypes.Frontend.CancelTask.In
public import ApiTypes.Frontend.ListDirs.In
public import ApiTypes.Frontend.PlanExtract.In
public import ApiTypes.Frontend.ApplyExtract.In
public import ApiTypes.Frontend.EnqueuePrompt.In
public import ApiTypes.Frontend.RemoveQueuedPrompt.In
public import ApiTypes.Frontend.UpdateQueuedPrompt.In
public import ApiTypes.Frontend.ClearPromptQueue.In
public import ApiTypes.Frontend.MoveQueuedPrompt.In
public import ApiTypes.Frontend.SendQueuedPromptNow.In
public import ApiTypes.Frontend.SetServerConfig.In
public import ApiTypes.Frontend.SetChatTimeout.In

@[expose] public section

namespace ApiTypes.Frontend.Envelope

open TsJsonCodecExtra
open ApiTypes.Frontend.SetCwd
open ApiTypes.Frontend.SetAutoExecute
open ApiTypes.Frontend.ExecuteBlock
open ApiTypes.Frontend.WriteBlock
open ApiTypes.Frontend.RunTurnCommands
open ApiTypes.Frontend.EditTurn
open ApiTypes.Frontend.SelectVariant
open ApiTypes.Frontend.SubmitPrompt
open ApiTypes.Frontend.ExportTab
open ApiTypes.Frontend.CancelTask
open ApiTypes.Frontend.ListDirs
open ApiTypes.Frontend.PlanExtract
open ApiTypes.Frontend.ApplyExtract
open ApiTypes.Frontend.EnqueuePrompt
open ApiTypes.Frontend.RemoveQueuedPrompt
open ApiTypes.Frontend.UpdateQueuedPrompt
open ApiTypes.Frontend.ClearPromptQueue
open ApiTypes.Frontend.MoveQueuedPrompt
open ApiTypes.Frontend.SendQueuedPromptNow
open ApiTypes.Frontend.SetServerConfig
open ApiTypes.Frontend.SetChatTimeout

inductive FrontendWsIn where
  | setCwd (value : SetCwdIn)
  | setAutoExecute (value : SetAutoExecuteIn)
  | executeBlock (value : ExecuteBlockIn)
  | writeBlock (value : WriteBlockIn)
  | runTurnCommands (value : RunTurnCommandsIn)
  | editTurn (value : EditTurnIn)
  | selectVariant (value : SelectVariantIn)
  | submitPrompt (value : SubmitPromptIn)
  | exportTab (value : ExportTabIn)
  | cancelTask (value : CancelTaskIn)
  | listDirs (value : ListDirsIn)
  | planExtract (value : PlanExtractIn)
  | applyExtract (value : ApplyExtractIn)
  | enqueuePrompt (value : EnqueuePromptIn)
  | removeQueuedPrompt (value : RemoveQueuedPromptIn)
  | updateQueuedPrompt (value : UpdateQueuedPromptIn)
  | clearPromptQueue (value : ClearPromptQueueIn)
  | moveQueuedPrompt (value : MoveQueuedPromptIn)
  | sendQueuedPromptNow (value : SendQueuedPromptNowIn)
  | setServerConfig (value : SetServerConfigIn)
  | setChatTimeout (value : SetChatTimeoutIn)
  deriving Inhabited

def relFile_ApiTypes_Frontend_Envelope_In := "frontend/envelope/in.ts"

def frontendWsInNamed : TsNamedCodec FrontendWsIn :=
  named relFile_ApiTypes_Frontend_Envelope_In "FrontendWsIn" <|
    tsSumCodec "FrontendWsIn" FrontendWsIn
      | .setCwd => setCwdInNamed.codec
      | .setAutoExecute => setAutoExecuteInNamed.codec
      | .executeBlock => executeBlockInNamed.codec
      | .writeBlock => writeBlockInNamed.codec
      | .runTurnCommands => runTurnCommandsInNamed.codec
      | .editTurn => editTurnInNamed.codec
      | .selectVariant => selectVariantInNamed.codec
      | .submitPrompt => submitPromptInNamed.codec
      | .exportTab => exportTabInNamed.codec
      | .cancelTask => cancelTaskInNamed.codec
      | .listDirs => listDirsInNamed.codec
      | .planExtract => planExtractInNamed.codec
      | .applyExtract => applyExtractInNamed.codec
      | .enqueuePrompt => enqueuePromptInNamed.codec
      | .removeQueuedPrompt => removeQueuedPromptInNamed.codec
      | .updateQueuedPrompt => updateQueuedPromptInNamed.codec
      | .clearPromptQueue => clearPromptQueueInNamed.codec
      | .moveQueuedPrompt => moveQueuedPromptInNamed.codec
      | .sendQueuedPromptNow => sendQueuedPromptNowInNamed.codec
      | .setServerConfig => setServerConfigInNamed.codec
      | .setChatTimeout => setChatTimeoutInNamed.codec

def inDecls : List TsDecl := [frontendWsInNamed.decl]

end ApiTypes.Frontend.Envelope
