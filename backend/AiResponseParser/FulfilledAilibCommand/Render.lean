module

public import AiResponseParser.FulfilledAilibCommand.Types

@[expose] public section

namespace AiResponseParser

def FulfilledAilibCommand.render : FulfilledAilibCommand → String
  | .showLinesResult path outcome => outcome.renderForPath "READ_FILE" path
  | .showMatchResult path outcome => outcome.renderForPath "SHOW_MATCH" path
  | .findLinesResult path outcome => outcome.renderForPath "FIND_LINES" path
  | .findLineResult path outcome => outcome.renderForPath "FIND_LINE" path
  | .rmResult path outcome => outcome.renderForPath "DELETE" path
  | .replaceLinesResult path outcome => outcome.renderForPath "REPLACE_LINES" path
  | .removeLinesResult path outcome => outcome.renderForPath "REMOVE_LINES" path
  | .replaceBetweenResult path outcome => outcome.renderForPath "REPLACE_BETWEEN" path
  | .replaceTextResult path outcome => outcome.renderForPath "REPLACE_TEXT" path
  | .ensureTextResult path outcome => outcome.renderForPath "ENSURE_TEXT" path
  | .replaceRegexResult path outcome => outcome.renderForPath "REPLACE_REGEX" path
  | .insertBeforeResult path outcome => outcome.renderForPath "INSERT_BEFORE" path
  | .insertAfterResult path outcome => outcome.renderForPath "INSERT_AFTER" path
  | .writeNewFileResult path outcome => outcome.renderForPath "WRITE" path
  | .runResult outcome => outcome.renderWithLabel "BASH"
  | .gitResult outcome => outcome.renderWithLabel "GIT"
  | .gitBranchResult outcome => outcome.renderWithLabel "GIT"
  | .gitRevResult outcome => outcome.renderWithLabel "GIT"
  | .gitIsCleanResult outcome => outcome.renderWithLabel "GIT"
  | .gitIsAncestorResult outcome => outcome.renderWithLabel "GIT"
  | .rgResult outcome => outcome.renderWithLabel "RG"
  | .fdResult outcome => outcome.renderWithLabel "FD"
  | .ghResult outcome => outcome.renderWithLabel "GH"
  | .cargoTestResult outcome => outcome.renderWithLabel "CARGO_TEST"
  | .cargoBuildResult outcome => outcome.renderWithLabel "CARGO_BUILD"
  | .cargoCheckResult outcome => outcome.renderWithLabel "CARGO_CHECK"
  | .cargoClippyResult outcome => outcome.renderWithLabel "CARGO_CLIPPY"
  | .rustfmtCheckResult outcome => outcome.renderWithLabel "RUSTFMT_CHECK"
  | .patchelfGuiResult outcome => outcome.renderWithLabel "PATCHELF_GUI"
  | .leanBeamEnsureResult outcome => outcome.renderWithLabel "LEAN_BEAM_ENSURE"
  | .leanBeamStopResult outcome => outcome.renderWithLabel "LEAN_BEAM_STOP"
  | .leanBeamResult outcome => outcome.renderWithLabel "LEAN_BEAM"
  | .leanLspResult outcome => outcome.renderWithLabel "LEAN_LSP"
  | .groqChatResult outcome => outcome.renderWithLabel "GROQ_CHAT"
  | .groqAgentResult outcome => outcome.renderWithLabel "GROQ_AGENT"

end AiResponseParser

