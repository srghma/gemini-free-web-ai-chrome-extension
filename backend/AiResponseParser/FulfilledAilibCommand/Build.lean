module

public import AiResponseParser.FulfilledAilibCommand.Types

@[expose] public section

namespace AiResponseParser

def FulfilledAilibCommand.fromCommandAndOutcome (cmd : AilibCommand) (outcome : ExecuteOutcome) : FulfilledAilibCommand :=
  match cmd with
  | .showLines path .. => .showLinesResult path (AilibOutcome.fromExecuteOutcome .showLines outcome)
  | .showMatch path .. => .showMatchResult path (AilibOutcome.fromExecuteOutcome .showMatch outcome)
  | .findLines path .. => .findLinesResult path (AilibOutcome.fromExecuteOutcome .findLines outcome)
  | .findLine path .. => .findLineResult path (AilibOutcome.fromExecuteOutcome .findLine outcome)
  | .replaceLines path .. => .replaceLinesResult path (AilibOutcome.fromExecuteOutcome .replaceLines outcome)
  | .removeLines path .. => .removeLinesResult path (AilibOutcome.fromExecuteOutcome .removeLines outcome)
  | .replaceBetween path .. => .replaceBetweenResult path (AilibOutcome.fromExecuteOutcome .replaceBetween outcome)
  | .replaceText path .. => .replaceTextResult path (AilibOutcome.fromExecuteOutcome .replaceText outcome)
  | .ensureText path .. => .ensureTextResult path (AilibOutcome.fromExecuteOutcome .ensureText outcome)
  | .replaceRegex path .. => .replaceRegexResult path (AilibOutcome.fromExecuteOutcome .replaceRegex outcome)
  | .insertBefore path .. => .insertBeforeResult path (AilibOutcome.fromExecuteOutcome .insertBefore outcome)
  | .insertAfter path .. => .insertAfterResult path (AilibOutcome.fromExecuteOutcome .insertAfter outcome)
  | .rm path => .rmResult path (AilibOutcome.fromExecuteOutcome .rm outcome)
  | .writeNewFile path .. => .writeNewFileResult path (AilibOutcome.fromExecuteOutcome .writeNewFile outcome)
  | .run .. => .runResult (AilibOutcome.fromExecuteOutcome .run outcome)
  | .git .. => .gitResult (AilibOutcome.fromExecuteOutcome .git outcome)
  | .gitBranch .. => .gitBranchResult (AilibOutcome.fromExecuteOutcome .gitBranch outcome)
  | .gitRev .. => .gitRevResult (AilibOutcome.fromExecuteOutcome .gitRev outcome)
  | .gitIsClean .. => .gitIsCleanResult (AilibOutcome.fromExecuteOutcome .gitIsClean outcome)
  | .gitIsAncestor .. => .gitIsAncestorResult (AilibOutcome.fromExecuteOutcome .gitIsAncestor outcome)
  | .rg .. => .rgResult (AilibOutcome.fromExecuteOutcome .rg outcome)
  | .fd .. => .fdResult (AilibOutcome.fromExecuteOutcome .fd outcome)
  | .gh .. => .ghResult (AilibOutcome.fromExecuteOutcome .gh outcome)
  | .cargoTest .. => .cargoTestResult (AilibOutcome.fromExecuteOutcome .cargoTest outcome)
  | .cargoBuild .. => .cargoBuildResult (AilibOutcome.fromExecuteOutcome .cargoBuild outcome)
  | .cargoCheck .. => .cargoCheckResult (AilibOutcome.fromExecuteOutcome .cargoCheck outcome)
  | .cargoClippy .. => .cargoClippyResult (AilibOutcome.fromExecuteOutcome .cargoClippy outcome)
  | .rustfmtCheck .. => .rustfmtCheckResult (AilibOutcome.fromExecuteOutcome .rustfmtCheck outcome)
  | .patchelfGui .. => .patchelfGuiResult (AilibOutcome.fromExecuteOutcome .patchelfGui outcome)
  | .leanBeamEnsure .. => .leanBeamEnsureResult (AilibOutcome.fromExecuteOutcome .leanBeamEnsure outcome)
  | .leanBeamStop .. => .leanBeamStopResult (AilibOutcome.fromExecuteOutcome .leanBeamStop outcome)
  | .leanBeam .. => .leanBeamResult (AilibOutcome.fromExecuteOutcome .leanBeam outcome)
  | .leanLsp .. => .leanLspResult (AilibOutcome.fromExecuteOutcome .leanLsp outcome)
  | .groqChat .. => .groqChatResult (AilibOutcome.fromExecuteOutcome .groqChat outcome)
  | .groqAgent .. => .groqAgentResult (AilibOutcome.fromExecuteOutcome .groqAgent outcome)

end AiResponseParser

