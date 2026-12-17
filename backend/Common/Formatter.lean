module

@[expose] public section

namespace Common

/-- Strip ANSI CSI escape sequences (`ESC [ ... finalByte`). -/
def stripAnsi (s : String) : String := Id.run do
  let bytes := s.toUTF8
  let mut out := ByteArray.emptyWithCapacity bytes.size
  let mut i : Nat := 0
  while i < bytes.size do
    let b := bytes[i]!
    if b == 0x1b && i + 1 < bytes.size && bytes[i + 1]! == 0x5b then
      let mut j := i + 2
      while j < bytes.size do
        let c := bytes[j]!
        j := j + 1
        if c >= 0x40 && c <= 0x7e then
          break
      i := j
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

private def isSilentOnSuccess (langUpper : String) : Bool :=
  langUpper == "CD" || langUpper == "WRITE_FILE" || langUpper == "WRITE" || langUpper == "DELETE_FILE" || langUpper == "DELETE"

/-- Combine stdout and stderr cleanly into a single output string. -/
def combineStdoutStderr (stdout stderr : String) : String :=
  let out := stdout.trimAsciiEnd.copy
  let err := stderr.trimAsciiEnd.copy
  if out.isEmpty then err
  else if err.isEmpty then out
  else out ++ "\n" ++ err

/-- Format execution output into the AI reply block (`PREVIOUS_<LANG>_OUTPUT` / `ERROR` / `TIMEOUT`). -/
def formatExecutionReply (lang : String) (exitCode : UInt32) (timedOut : Bool) (rawOutput : String)
    (maxChars : Nat := 12000) : String :=
  let langUpper := (if lang.trimAscii.isEmpty then "PYTHON" else lang.trimAscii.copy).toUpper
  let clean := stripAnsi rawOutput
  let output := (truncateOutput clean maxChars).trimAscii.copy
  if timedOut then
    (s!"PREVIOUS_{langUpper}_TIMEOUT\n{output}").trimAscii.copy
  else if exitCode != 0 then
    (s!"PREVIOUS_{langUpper}_ERROR (status={exitCode})\n{output}").trimAscii.copy
  else if isSilentOnSuccess langUpper then
    ""
  else
    (s!"PREVIOUS_{langUpper}_OUTPUT\n{output}").trimAscii.copy

/-- Join non-empty execution replies with blank lines. -/
def groupReplies (replies : List String) : String :=
  let nonEmpty := replies.filterMap fun r =>
    let t := r.trimAscii.copy
    if t.isEmpty then none else some t
  String.intercalate "\n\n" nonEmpty

end Common
