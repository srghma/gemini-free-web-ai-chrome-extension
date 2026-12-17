module

public import AiResponseParser
public import ApiTypes.Frontend.GetState.Out
public import Common.CommandExec

@[expose] public section

namespace Server

open AiResponseParser
open ApiTypes.Frontend.GetState

/-- A single unit of work in the global sequential queue. -/
structure Task where
  id : Nat
  tabId : String
  cmd : ToolCommand
  batchId : Nat
  blockId? : Option String := none
  action : CodeBlockAction := .execute
  autoSubmit : Bool := true
  displayPath : String := ""
  langLabel : String := ""
  timeoutSec : Nat := 60

/-- Construct a `Task` deriving display metadata from `ToolCommand`. -/
def Task.ofToolCommand (id : Nat) (tabId : String) (cmd : ToolCommand) (batchId : Nat)
    (blockId? : Option String := none) (action : CodeBlockAction := .execute)
    (autoSubmit : Bool := true) : Task :=
  { id := id
    tabId := tabId
    cmd := cmd
    batchId := batchId
    blockId? := blockId?
    action := action
    autoSubmit := autoSubmit
    displayPath := Common.toolCommandPath cmd
    langLabel := Common.toolCommandLabel cmd
    timeoutSec := Common.toolCommandTimeoutSec cmd }

/-- Result of running a task. -/
structure TaskResult where
  taskId : Nat
  exitCode : UInt32
  timedOut : Bool
  cancelled : Bool
  stdout : String
  stderr : String
  deriving Repr, Inhabited

end Server
