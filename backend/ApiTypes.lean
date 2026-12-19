module

public import ApiTypes.Common.PreferenceVote.Types
public import ApiTypes.Common.Turn.Types
public import ApiTypes.Extension.Envelope.In
public import ApiTypes.Extension.ExportChatJson.In
public import ApiTypes.Extension.SelectVariant.Out
public import ApiTypes.Extension.StatusRunning.Out
public import ApiTypes.Extension.ServerConfig.Out
public import ApiTypes.Extension.SubmitPrompt.Out
public import ApiTypes.Extension.TabChatUpdate.In
public import ApiTypes.Extension.TabConnected.In
public import ApiTypes.Extension.TabDisconnected.In
public import ApiTypes.Extension.TriggerExport.Out
public import ApiTypes.Frontend.ApplyExtract.In
public import ApiTypes.Frontend.ApplyExtract.Out
public import ApiTypes.Frontend.CancelTask.In
public import ApiTypes.Frontend.CancelTask.Out
public import ApiTypes.Frontend.ClearPromptQueue.In
public import ApiTypes.Frontend.ClearPromptQueue.Out
public import ApiTypes.Frontend.EditTurn.In
public import ApiTypes.Frontend.EditTurn.Out
public import ApiTypes.Frontend.EnqueuePrompt.In
public import ApiTypes.Frontend.EnqueuePrompt.Out
public import ApiTypes.Frontend.Envelope.In
public import ApiTypes.Frontend.Envelope.Out
public import ApiTypes.Frontend.ExecuteBlock.In
public import ApiTypes.Frontend.ExecuteBlock.Out
public import ApiTypes.Frontend.ExportTab.In
public import ApiTypes.Frontend.ExportTab.Out
public import ApiTypes.Frontend.GetState.Out
public import ApiTypes.Frontend.GetState.GlobalSettings
public import ApiTypes.Frontend.GetState.ChatSettings
public import ApiTypes.Frontend.ListDirs.In
public import ApiTypes.Frontend.ListDirs.Out
public import ApiTypes.Frontend.MoveQueuedPrompt.In
public import ApiTypes.Frontend.MoveQueuedPrompt.Out
public import ApiTypes.Frontend.PlanExtract.In
public import ApiTypes.Frontend.PlanExtract.Out
public import ApiTypes.Frontend.RemoveQueuedPrompt.In
public import ApiTypes.Frontend.RemoveQueuedPrompt.Out
public import ApiTypes.Frontend.RunTurnCommands.In
public import ApiTypes.Frontend.RunTurnCommands.Out
public import ApiTypes.Frontend.SelectVariant.In
public import ApiTypes.Frontend.SelectVariant.Out
public import ApiTypes.Frontend.SendQueuedPromptNow.In
public import ApiTypes.Frontend.SendQueuedPromptNow.Out
public import ApiTypes.Frontend.SetAutoExecute.In
public import ApiTypes.Frontend.SetChatTimeout.In
public import ApiTypes.Frontend.SetAutoExecute.Out
public import ApiTypes.Frontend.SetCwd.In
public import ApiTypes.Frontend.SetCwd.Out
public import ApiTypes.Frontend.SetServerConfig.In
public import ApiTypes.Frontend.SetServerConfig.Out
public import ApiTypes.Frontend.SubmitPrompt.In
public import ApiTypes.Frontend.SubmitPrompt.Out
public import ApiTypes.Frontend.UpdateQueuedPrompt.In
public import ApiTypes.Frontend.UpdateQueuedPrompt.Out
public import ApiTypes.Frontend.WriteBlock.In
public import ApiTypes.Frontend.WriteBlock.Out

@[expose] public section


namespace ApiTypes

def allTsDecls : List TsJsonCodecExtra.TsDecl :=
  [{ relFile := "common/valid_minutes_duration.ts", tsName := "ValidMinutesDuration",
     body := .intersection [.number, .object [{ name := "__brand", type := .literal "ValidMinutesDuration" }]] }]
  ++ ApiTypes.Common.Turn.decls
  ++ ApiTypes.Common.PreferenceVote.decls
  ++ ApiTypes.Extension.TabConnected.decls
  ++ ApiTypes.Extension.TabChatUpdate.decls
  ++ ApiTypes.Extension.TabDisconnected.decls
  ++ ApiTypes.Extension.ExportChatJson.decls
  ++ ApiTypes.Extension.Envelope.decls
  ++ ApiTypes.Extension.StatusRunning.decls
  ++ ApiTypes.Extension.ServerConfig.decls
  ++ ApiTypes.Extension.SubmitPrompt.decls
  ++ ApiTypes.Extension.SelectVariant.decls
  ++ ApiTypes.Extension.TriggerExport.decls
  ++ ApiTypes.Frontend.GetState.outDecls
  ++ ApiTypes.Frontend.GetState.globalSettingsOutDecls
  ++ ApiTypes.Frontend.GetState.chatSettingsOutDecls
  ++ ApiTypes.Frontend.SetCwd.inDecls
  ++ ApiTypes.Frontend.SetCwd.outDecls
  ++ ApiTypes.Frontend.SetAutoExecute.inDecls
  ++ ApiTypes.Frontend.SetChatTimeout.inDecls
  ++ ApiTypes.Frontend.SetAutoExecute.outDecls
  ++ ApiTypes.Frontend.ExecuteBlock.inDecls
  ++ ApiTypes.Frontend.ExecuteBlock.outDecls
  ++ ApiTypes.Frontend.WriteBlock.inDecls
  ++ ApiTypes.Frontend.WriteBlock.outDecls
  ++ ApiTypes.Frontend.RunTurnCommands.inDecls
  ++ ApiTypes.Frontend.RunTurnCommands.outDecls
  ++ ApiTypes.Frontend.EditTurn.inDecls
  ++ ApiTypes.Frontend.EditTurn.outDecls
  ++ ApiTypes.Frontend.SelectVariant.inDecls
  ++ ApiTypes.Frontend.SelectVariant.outDecls
  ++ ApiTypes.Frontend.SubmitPrompt.inDecls
  ++ ApiTypes.Frontend.SubmitPrompt.outDecls
  ++ ApiTypes.Frontend.ExportTab.inDecls
  ++ ApiTypes.Frontend.ExportTab.outDecls
  ++ ApiTypes.Frontend.CancelTask.inDecls
  ++ ApiTypes.Frontend.CancelTask.outDecls
  ++ ApiTypes.Frontend.ListDirs.inDecls
  ++ ApiTypes.Frontend.ListDirs.outDecls
  ++ ApiTypes.Frontend.PlanExtract.inDecls
  ++ ApiTypes.Frontend.PlanExtract.outDecls
  ++ ApiTypes.Frontend.ApplyExtract.inDecls
  ++ ApiTypes.Frontend.ApplyExtract.outDecls
  ++ ApiTypes.Frontend.EnqueuePrompt.inDecls
  ++ ApiTypes.Frontend.EnqueuePrompt.outDecls
  ++ ApiTypes.Frontend.RemoveQueuedPrompt.inDecls
  ++ ApiTypes.Frontend.RemoveQueuedPrompt.outDecls
  ++ ApiTypes.Frontend.UpdateQueuedPrompt.inDecls
  ++ ApiTypes.Frontend.UpdateQueuedPrompt.outDecls
  ++ ApiTypes.Frontend.ClearPromptQueue.inDecls
  ++ ApiTypes.Frontend.ClearPromptQueue.outDecls
  ++ ApiTypes.Frontend.MoveQueuedPrompt.inDecls
  ++ ApiTypes.Frontend.MoveQueuedPrompt.outDecls
  ++ ApiTypes.Frontend.SendQueuedPromptNow.inDecls
  ++ ApiTypes.Frontend.SendQueuedPromptNow.outDecls
  ++ ApiTypes.Frontend.SetServerConfig.inDecls
  ++ ApiTypes.Frontend.SetServerConfig.outDecls
  ++ ApiTypes.Frontend.Envelope.inDecls
  ++ ApiTypes.Frontend.Envelope.outDecls

end ApiTypes
