module

public import AiResponseParser.AilibCommand
public import AiResponseParser.FulfilledCommand
public import AiResponseParser.FulfilledAilibCommand.Outcome

@[expose] public section

namespace AiResponseParser

inductive FulfilledAilibCommand where
  | showLinesResult (path : ValidFilePath) (outcome : AilibOutcome .showLines)
  | showMatchResult (path : ValidFilePath) (outcome : AilibOutcome .showMatch)
  | findLinesResult (path : ValidFilePath) (outcome : AilibOutcome .findLines)
  | findLineResult (path : ValidFilePath) (outcome : AilibOutcome .findLine)
  | rmResult (path : ValidFilePath) (outcome : AilibOutcome .rm)
  | replaceLinesResult (path : ValidFilePath) (outcome : AilibOutcome .replaceLines)
  | removeLinesResult (path : ValidFilePath) (outcome : AilibOutcome .removeLines)
  | replaceBetweenResult (path : ValidFilePath) (outcome : AilibOutcome .replaceBetween)
  | replaceTextResult (path : ValidFilePath) (outcome : AilibOutcome .replaceText)
  | ensureTextResult (path : ValidFilePath) (outcome : AilibOutcome .ensureText)
  | replaceRegexResult (path : ValidFilePath) (outcome : AilibOutcome .replaceRegex)
  | insertBeforeResult (path : ValidFilePath) (outcome : AilibOutcome .insertBefore)
  | insertAfterResult (path : ValidFilePath) (outcome : AilibOutcome .insertAfter)
  | writeNewFileResult (path : ValidFilePath) (outcome : AilibOutcome .writeNewFile)
  | runResult (outcome : AilibOutcome .run)
  | gitResult (outcome : AilibOutcome .git)
  | gitBranchResult (outcome : AilibOutcome .gitBranch)
  | gitRevResult (outcome : AilibOutcome .gitRev)
  | gitIsCleanResult (outcome : AilibOutcome .gitIsClean)
  | gitIsAncestorResult (outcome : AilibOutcome .gitIsAncestor)
  | rgResult (outcome : AilibOutcome .rg)
  | fdResult (outcome : AilibOutcome .fd)
  | ghResult (outcome : AilibOutcome .gh)
  | cargoTestResult (outcome : AilibOutcome .cargoTest)
  | cargoBuildResult (outcome : AilibOutcome .cargoBuild)
  | cargoCheckResult (outcome : AilibOutcome .cargoCheck)
  | cargoClippyResult (outcome : AilibOutcome .cargoClippy)
  | rustfmtCheckResult (outcome : AilibOutcome .rustfmtCheck)
  | patchelfGuiResult (outcome : AilibOutcome .patchelfGui)
  | leanBeamEnsureResult (outcome : AilibOutcome .leanBeamEnsure)
  | leanBeamStopResult (outcome : AilibOutcome .leanBeamStop)
  | leanBeamResult (outcome : AilibOutcome .leanBeam)
  | leanLspResult (outcome : AilibOutcome .leanLsp)
  | groqChatResult (outcome : AilibOutcome .groqChat)
  | groqAgentResult (outcome : AilibOutcome .groqAgent)
  deriving BEq, Hashable

end AiResponseParser

