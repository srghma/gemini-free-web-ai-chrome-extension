module

public import NonEmpty.String.Basic

@[expose] public section

namespace Common

open NonEmpty.String

/-- Strip ANSI CSI escape sequences (`ESC [ ... finalByte`). -/
def stripAnsi (s : String) : String := Id.run do
  let bytes := s.toUTF8
  let mut out := ByteArray.emptyWithCapacity bytes.size
  let mut i : Nat := 0
  while hi : i < bytes.size do
    let b := bytes[i]'hi
    if b == 0x1b then
      if hNext : i + 1 < bytes.size then
        if bytes[i + 1]'hNext == 0x5b then
          let mut j := i + 2
          while hj : j < bytes.size do
            let c := bytes[j]'hj
            j := j + 1
            if c >= 0x40 && c <= 0x7e then
              break
          i := j
        else
          out := out.push b
          i := i + 1
      else
        out := out.push b
        i := i + 1
    else
      out := out.push b
      i := i + 1
  return String.fromUTF8Lossy out

/-- Truncate output if it exceeds `maxChars`, keeping head and tail context. -/
def truncateOutput (s : String) (maxChars : Nat := 12000) : String :=
  if s.length <= maxChars then s
  else
    let half := maxChars / 2
    let head := (s.toSlice.take half).copy
    let tail := (s.toSlice.takeEnd half).copy
    let omitted := s.length - (head.length + tail.length)
    s!"{head}\n... [truncated {omitted} chars] ...\n{tail}"

/-- Combine stdout and stderr cleanly into a single output string. -/
def combineStdoutStderr (stdout stderr : String) : String :=
  let out := stdout.trimAsciiEnd.copy
  let err := stderr.trimAsciiEnd.copy
  if out.isEmpty then err
  else if err.isEmpty then out
  else out ++ "\n" ++ err

/-- Format a concise execution result for the AI, preserving status and captured output. -/
def formatExecutionReply (lang : String) (exitCode : UInt32) (timedOut : Bool) (rawOutput : String)
    (maxChars : Nat := 12000) : NonEmptyString :=
  let langUpper := (if lang.trimAscii.isEmpty then "PYTHON" else lang.trimAscii.copy).toUpper
  let clean := stripAnsi rawOutput
  let output := (truncateOutput clean maxChars).trimAscii.copy
  let result :=
    if timedOut then s!"TIMEOUT ({langUpper})\n{output}"
    else if exitCode != 0 then s!"ERROR ({langUpper}, exit={exitCode})\n{output}"
    else s!"OK ({langUpper})\n{output}"
  (NonEmptyString.fromString? result.trimAscii.copy).getD
    ⟨"OK (no output)", by decide⟩

/-- Join non-empty execution replies with blank lines. -/
def groupReplies (replies : List String) : String :=
  let nonEmpty := replies.filterMap fun r =>
    let t := r.trimAscii.copy
    if t.isEmpty then none else some t
  String.intercalate "\n\n" nonEmpty

end Common
