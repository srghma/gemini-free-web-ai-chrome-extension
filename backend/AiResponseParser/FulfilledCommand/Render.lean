module

public import AiResponseParser.FulfilledCommand.Types

@[expose] public section

namespace AiResponseParser

def ExecuteOutcome.renderWithLabel (label : String) : ExecuteOutcome → String
  | .ok output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"OK ({label})" else s!"OK ({label})\n{t}"
  | .failed exitCode output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"ERROR ({label}, exit={exitCode})" else s!"ERROR ({label}, exit={exitCode})\n{t}"
  | .timedOut output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"TIMEOUT ({label})" else s!"TIMEOUT ({label})\n{t}"
  | .cancelled output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"CANCELLED ({label})" else s!"CANCELLED ({label})\n{t}"
  | .skipped => s!"SKIPPED ({label})"

def WriteOutcome.render (path : ValidFilePath) : WriteOutcome → String
  | .ok msg =>
    let t := msg.trimAscii.copy
    if t.isEmpty then s!"OK (WRITE) {path}" else s!"OK (WRITE)\n{t}"
  | .failed err =>
    let t := err.trimAscii.copy
    if t.isEmpty then s!"ERROR (WRITE) {path}" else s!"ERROR (WRITE)\n{t}"
  | .timedOut output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"TIMEOUT (WRITE) {path}" else s!"TIMEOUT (WRITE)\n{t}"
  | .cancelled => s!"CANCELLED (WRITE) {path}"
  | .skipped => s!"SKIPPED (WRITE) {path}"

def CdOutcome.render (path : ValidFilePath) : CdOutcome → String
  | .ok resolved => s!"OK (CD)\n{resolved}"
  | .failed err =>
    let t := err.trimAscii.copy
    if t.isEmpty then s!"ERROR (CD) {path}" else s!"ERROR (CD)\n{t}"
  | .timedOut output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"TIMEOUT (CD) {path}" else s!"TIMEOUT (CD)\n{t}"
  | .cancelled => s!"CANCELLED (CD) {path}"
  | .skipped => s!"SKIPPED (CD) {path}"

def DeleteOutcome.render (path : ValidFilePath) : DeleteOutcome → String
  | .ok msg =>
    let t := msg.trimAscii.copy
    if t.isEmpty then s!"OK (DELETE) {path}" else s!"OK (DELETE)\n{t}"
  | .failed err =>
    let t := err.trimAscii.copy
    if t.isEmpty then s!"ERROR (DELETE) {path}" else s!"ERROR (DELETE)\n{t}"
  | .timedOut output =>
    let t := output.trimAscii.copy
    if t.isEmpty then s!"TIMEOUT (DELETE) {path}" else s!"TIMEOUT (DELETE)\n{t}"
  | .cancelled => s!"CANCELLED (DELETE) {path}"
  | .skipped => s!"SKIPPED (DELETE) {path}"

def FulfilledCommand.render : FulfilledCommand → String
  | .executeResult outcome => outcome.renderWithLabel "EXECUTE"
  | .writeResult path outcome => outcome.render path
  | .cdResult path outcome => outcome.render path
  | .deleteResult path outcome => outcome.render path

end AiResponseParser
