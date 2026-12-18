module

public import Std.Time
public import Std.Sync.Mutex
public import ApiTypes.Frontend.GetState.Out
public import Server.Config

@[expose] public section

namespace Server

open Std.Time
open ApiTypes.Frontend.GetState

def tmpLogsDir : System.FilePath := "/tmp/gemini_bridge_logs"
def maxPromptOutputChars : Nat := 8000
def maxKeptTmpLogs : Nat := 20

structure FileStats where
  lines : Nat := 0
  chars : Nat := 0
  deriving Inhabited

structure FileLogger where
  execLogPath : System.FilePath
  rawLogPath : System.FilePath
  stats : Std.Mutex (List (String × FileStats))

def FileLogger.new (cfg : ServerConfig) : IO FileLogger := do
  let execEnv ← IO.getEnv "GEMINI_BRIDGE_LOG_FILE"
  let rawEnv ← IO.getEnv "GEMINI_BRIDGE_RAW_LOG_FILE"
  let execPath : System.FilePath := match execEnv with
    | some p => if !p.trimAscii.isEmpty then ⟨p⟩ else ⟨s!"{cfg.stateDir}/bridge_execution.log"⟩
    | none => ⟨s!"{cfg.stateDir}/bridge_execution.log"⟩
  let rawPath : System.FilePath := match rawEnv with
    | some p => if !p.trimAscii.isEmpty then ⟨p⟩ else ⟨s!"{cfg.stateDir}/bridge_websocket_raw.log"⟩
    | none => ⟨s!"{cfg.stateDir}/bridge_websocket_raw.log"⟩
  let stats ← Std.Mutex.new []
  return { execLogPath := execPath, rawLogPath := rawPath, stats := stats }

def nowIsoSec : IO String := do
  let ts ← Timestamp.now
  let dt := DateTime.ofTimestamp ts .UTC
  return dt.format "yyyy-MM-dd HH:mm:ss"

def nowIsoCompact : IO String := do
  let ts ← Timestamp.now
  let dt := DateTime.ofTimestamp ts .UTC
  return dt.format "yyyy-MM-dd'T'HH-mm-ss"

def countNewlines (s : String) : Nat :=
  s.foldl (fun acc c => if c == '\n' then acc + 1 else acc) 0

def initFileStats (path : System.FilePath) : IO FileStats := do
  if !(← path.pathExists) then
    return {}
  try
    let content ← IO.FS.readFile path
    return { lines := countNewlines content, chars := content.toUTF8.size }
  catch _ =>
    return {}

def rotateLogFile (path : System.FilePath) (maxBackups : Nat) : IO Unit := do
  let base := path.toString
  if maxBackups == 0 then
    if ← path.pathExists then
      IO.FS.writeFile path ""
    return
  let oldest : System.FilePath := ⟨s!"{base}.{maxBackups}"⟩
  if ← oldest.pathExists then
    try IO.FS.removeFile oldest catch _ => pure ()
  let mut i := maxBackups - 1
  while i >= 1 do
    let src : System.FilePath := ⟨s!"{base}.{i}"⟩
    let dst : System.FilePath := ⟨s!"{base}.{i + 1}"⟩
    if ← src.pathExists then
      try IO.FS.rename src dst catch _ => pure ()
    if i == 1 then break
    i := i - 1
  if ← path.pathExists then
    try IO.FS.rename path ⟨s!"{base}.1"⟩ catch _ => pure ()

def appendWithRotation (logger : FileLogger) (path : System.FilePath) (chunk : String)
    (cfg : LogRotationConfig) : IO Unit := do
  let key := path.toString
  let initStats ← do
    let map ← logger.stats.atomically get
    match map.find? (fun p => p.1 == key) with
    | some (_, s) => pure s
    | none => initFileStats path
  let mut st := initStats
  if st.lines >= cfg.maxLines || st.chars >= cfg.maxChars then
    rotateLogFile path cfg.maxBackups
    st := { lines := 0, chars := 0 }
  if let some parent := path.parent then
    IO.FS.createDirAll parent
  let handle ← IO.FS.Handle.mk path .append
  handle.putStr chunk
  handle.flush
  let next : FileStats := {
    lines := st.lines + countNewlines chunk
    chars := st.chars + chunk.toUTF8.size
  }
  logger.stats.atomically do
    let map ← get
    set ((key, next) :: map.filter (fun p => p.1 != key))

def FileLogger.logExecution (logger : FileLogger) (entry : String) (cfg : LogRotationConfig) : IO Unit := do
  try
    let ts ← nowIsoSec
    appendWithRotation logger logger.execLogPath s!"[{ts}] {entry}\n" cfg
  catch _ => pure ()

def FileLogger.logRawWs (logger : FileLogger) (direction tabId message : String)
    (cfg : LogRotationConfig) : IO Unit := do
  try
    let ts ← nowIsoSec
    let tid := if tabId.isEmpty then "unknown" else tabId
    appendWithRotation logger logger.rawLogPath s!"[{ts}] [{direction}] [{tid}] {message}\n" cfg
  catch _ => pure ()

def pruneOldTmpLogs (maxFiles : Nat := maxKeptTmpLogs) : IO Unit := do
  try
    if !(← tmpLogsDir.pathExists) then return
    let entries ← tmpLogsDir.readDir
    let mut files : Array (System.FilePath × Int) := #[]
    for e in entries do
      let name := e.fileName
      if name.startsWith "cmd_" && name.endsWith ".log" then
        let md ← e.path.metadata
        let mtimeSec : Int := md.modified.sec
        files := files.push (e.path, mtimeSec)
    let sorted := files.qsort (fun a b => a.2 < b.2)
    if sorted.size > maxFiles then
      let dropCount := sorted.size - maxFiles
      for h : i in [0:dropCount] do
        let file := sorted[i]'(by
          have hUpper : i < dropCount := by simpa using h.upper
          omega)
        (try IO.FS.removeFile file.1 catch _ => pure ())
  catch _ => pure ()

def saveAndTruncateOutput (lang output : String) (tabId : String := "") : IO String := do
  if output.isEmpty then return ""
  let mut logFileStr := ""
  try
    IO.FS.createDirAll tmpLogsDir
    let ts ← nowIsoCompact
    let ns ← IO.monoNanosNow
    let tabSuffix := if tabId.isEmpty then "" else s!"_{tabId}"
    let logFile : System.FilePath := tmpLogsDir / s!"cmd_{ts}_{ns}{tabSuffix}_{lang}.log"
    IO.FS.writeFile logFile output
    logFileStr := logFile.toString
    pruneOldTmpLogs
  catch _ => pure ()
  if output.length <= maxPromptOutputChars then
    return output
  let headLen := 3500
  let midLen := 1000
  let tailLen := 3500
  let head := (output.toSlice.take headLen).copy
  let midStart := max headLen ((output.length / 2) - (midLen / 2))
  let mid := ((output.toSlice.drop midStart).take midLen).copy
  let tail := (output.toSlice.takeEnd tailLen).copy
  return s!"{head}\n\n--- [OUTPUT TRUNCATED: {output.length} chars total. Showing first {headLen}, middle {midLen}, and last {tailLen} chars. Full log saved to: {logFileStr}] ---\n\n{mid}\n\n--- [... middle omitted ...] ---\n\n{tail}"

end Server
