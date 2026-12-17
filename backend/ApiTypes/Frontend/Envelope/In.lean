import TsJsonCodecExtra
import ApiTypes.Frontend.SetCwd.In
import ApiTypes.Frontend.SetAutoExecute.In
import ApiTypes.Frontend.ExecuteBlock.In
import ApiTypes.Frontend.WriteBlock.In
import ApiTypes.Frontend.RunTurnCommands.In
import ApiTypes.Frontend.EditTurn.In
import ApiTypes.Frontend.SelectVariant.In
import ApiTypes.Frontend.SubmitPrompt.In
import ApiTypes.Frontend.ExportTab.In
import ApiTypes.Frontend.CancelTask.In
import ApiTypes.Frontend.ListDirs.In
import ApiTypes.Frontend.PlanExtract.In
import ApiTypes.Frontend.ApplyExtract.In
import ApiTypes.Frontend.EnqueuePrompt.In
import ApiTypes.Frontend.RemoveQueuedPrompt.In
import ApiTypes.Frontend.UpdateQueuedPrompt.In
import ApiTypes.Frontend.ClearPromptQueue.In
import ApiTypes.Frontend.MoveQueuedPrompt.In
import ApiTypes.Frontend.SendQueuedPromptNow.In
import ApiTypes.Frontend.SetServerConfig.In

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
  deriving Inhabited

private def relFile := "frontend/envelope/in.ts"

def frontendWsInNamed : TsNamedCodec FrontendWsIn :=
  named relFile "FrontendWsIn" <|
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

def inDecls : List TsDecl := [frontendWsInNamed.decl]

end ApiTypes.Frontend.Envelope
