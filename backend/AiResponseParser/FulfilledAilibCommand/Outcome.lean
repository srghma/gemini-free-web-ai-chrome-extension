module

public import AiResponseParser.FulfilledCommand.Types

@[expose] public section

namespace AiResponseParser

inductive AilibOperation where
  | showLines | showMatch | findLines | findLine
  | replaceLines | removeLines | rm | replaceBetween | replaceText
  | ensureText | replaceRegex | insertBefore | insertAfter | writeNewFile
  | run | git | gitBranch | gitRev | gitIsClean | gitIsAncestor
  | rg | fd | gh | cargoTest | cargoBuild | cargoCheck | cargoClippy
  | rustfmtCheck | patchelfGui | leanBeamEnsure | leanBeamStop | leanBeam
  | leanLsp | groqChat | groqAgent
  deriving BEq, Hashable, DecidableEq

inductive AilibOutcome (operation : AilibOperation) where
  | ok (output : String)
  | failed (exitCode : Option UInt32) (output : String)
  | timedOut (output : String)
  | cancelled (output : String)
  | skipped
  deriving BEq, Hashable

def AilibOutcome.fromExecuteOutcome (operation : AilibOperation) : ExecuteOutcome → AilibOutcome operation
  | .ok output => .ok output
  | .failed exitCode output => .failed (some exitCode) output
  | .timedOut output => .timedOut output
  | .cancelled output => .cancelled output
  | .skipped => .skipped

def AilibOutcome.renderWithLabel (label : String) : AilibOutcome operation → String
  | .ok output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"OK ({label})" else s!"OK ({label})\n{text}"
  | .failed exitCode output =>
    let text := output.trimAscii.copy
    let code := exitCode.map (fun code => s!", exit={code}") |>.getD ""
    if text.isEmpty then s!"ERROR ({label}{code})" else s!"ERROR ({label}{code})\n{text}"
  | .timedOut output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"TIMEOUT ({label})" else s!"TIMEOUT ({label})\n{text}"
  | .cancelled output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"CANCELLED ({label})" else s!"CANCELLED ({label})\n{text}"
  | .skipped => s!"SKIPPED ({label})"

def AilibOutcome.renderForPath (label : String) (path : ValidFilePath)
    (outcome : AilibOutcome operation) : String :=
  match outcome with
  | .ok output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"OK ({label}) {path}" else s!"OK ({label})\n{text}"
  | .failed _ output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"ERROR ({label}) {path}" else s!"ERROR ({label})\n{text}"
  | .timedOut output =>
    let text := output.trimAscii.copy
    if text.isEmpty then s!"TIMEOUT ({label}) {path}" else s!"TIMEOUT ({label})\n{text}"
  | .cancelled _ => s!"CANCELLED ({label}) {path}"
  | .skipped => s!"SKIPPED ({label}) {path}"

end AiResponseParser
