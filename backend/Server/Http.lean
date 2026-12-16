import Server.State
import Server.Queue
import Server.Task
import Lean.Data.Json
import Std.Http

open Std Async Http
open Std.Http.Server

namespace Server

/-! ## JSON helpers -/

private def jStr (s : String) : Lean.Json := Lean.Json.str s
private def jNum (n : Nat) : Lean.Json := Lean.Json.num (n : Int)

/-- JSON for one task result. -/
private def resultToJson (r : TaskResult) : Lean.Json :=
  Lean.Json.mkObj [
    ("taskId", jNum r.taskId),
    ("exitCode", jNum r.exitCode.toNat),
    ("timedOut", Lean.Json.bool r.timedOut),
    ("cancelled", Lean.Json.bool r.cancelled),
    ("stdout", jStr r.stdout),
    ("stderr", jStr r.stderr)
  ]

/-- JSON for the current state snapshot. -/
private def stateToJson (rt : RuntimeState) : IO Lean.Json := do
  let q ← rt.queue.atomically (return (← get))
  let results ← rt.results.atomically (return (← get))
  let pendingJson := q.pending.map (fun t =>
    Lean.Json.mkObj [
      ("id", jNum t.id),
      ("tabId", jStr t.tabId),
      ("mutability", jStr (repr t.mutability |>.pretty)),
      ("batchId", jNum t.batchId)
    ])
  let runningJson := Lean.Json.arr <| (q.runningReadonly.map jNum) ++
    (match q.runningMutating with | some id => #[jNum id] | none => #[])
  let resultsJson := Lean.Json.arr ((results.map (fun (_, r) => resultToJson r)).toArray)
  return Lean.Json.mkObj [
    ("pending", Lean.Json.arr pendingJson),
    ("running", runningJson),
    ("results", resultsJson),
    ("isIdle", Lean.Json.bool (isIdle q))
  ]

/-- Parse a JSON task request. Returns `none` on malformed input. -/
private def parseTaskRequest (body : String) : Option (String × TaskKind × Mutability) := do
  let j ← Lean.Json.parse body |>.toOption
  let tabId ← j.getObjValAs? String "tabId" |>.toOption
  let kindStr ← j.getObjValAs? String "kind" |>.toOption
  let mutStr ← j.getObjValAs? String "mutability" |>.toOption
  let muty ← match mutStr with
    | "readonly" => pure Mutability.readonly
    | "unknownOrKnownMutating" => pure Mutability.unknownOrKnownMutating
    | _ => none
  let kind ← match kindStr with
    | "execute" =>
      let lang ← j.getObjValAs? String "lang" |>.toOption
      let code ← j.getObjValAs? String "code" |>.toOption
      let timeout := (j.getObjValAs? Nat "timeoutSec" |>.toOption).getD 60
      pure (TaskKind.execute lang code timeout)
    | "writeFile" =>
      let path ← j.getObjValAs? String "path" |>.toOption
      let content ← j.getObjValAs? String "content" |>.toOption
      pure (TaskKind.writeFile path content)
    | "deleteFile" =>
      let path ← j.getObjValAs? String "path" |>.toOption
      pure (TaskKind.deleteFile path)
    | "cd" =>
      let path ← j.getObjValAs? String "path" |>.toOption
      pure (TaskKind.cd path)
    | _ => none
  pure (tabId, kind, muty)

/-- Enqueue a batch of tasks from a JSON array body. Returns the created task ids. -/
private def enqueueBatch (rt : RuntimeState) (body : String) : IO (Except String (List Nat)) := do
  let batchId ← allocBatch rt
  match Lean.Json.parse body with
  | .error e => return .error s!"invalid JSON: {e}"
  | .ok j =>
    match j.getArr? with
    | .error e => return .error s!"expected array: {e}"
    | .ok arr =>
      let mut ids : List Nat := []
      let mut q ← rt.queue.atomically (return (← get))
      for item in arr do
        let bodyStr := item.compress
        match parseTaskRequest bodyStr with
        | none => return .error "invalid task entry"
        | some (tabId, kind, muty) =>
          let (q', task) := enqueue q tabId kind muty batchId
          q := q'
          ids := task.id :: ids
      rt.queue.atomically (set q)
      rt.notifyWorker
      return .ok ids.reverse

/-- GET /api/state -/
private def handleState (rt : RuntimeState) : ContextAsync (Response Body.Any) := do
  let j ← stateToJson rt
  Response.ok |>.header! "Access-Control-Allow-Origin" "*"
    |>.header! "Content-Type" "application/json"
    |>.text j.compress

/-- POST /api/enqueue -/
private def handleEnqueue (rt : RuntimeState) (req : Request Body.Stream) :
    ContextAsync (Response Body.Any) := do
  let body : String ← req.body.readAll (maximumSize := some 1000000)
  match ← enqueueBatch rt body with
  | .ok ids =>
    let j := Lean.Json.mkObj [("ids", Lean.Json.arr ((ids.map jNum).toArray))]
    Response.ok |>.header! "Access-Control-Allow-Origin" "*"
      |>.header! "Content-Type" "application/json"
      |>.text j.compress
  | .error msg =>
    let j := Lean.Json.mkObj [("error", jStr msg)]
    Response.badRequest |>.header! "Access-Control-Allow-Origin" "*"
      |>.header! "Content-Type" "application/json"
      |>.text j.compress

/-- POST /api/cancel/<id> -/
private def handleCancel (rt : RuntimeState) (idStr : String) : ContextAsync (Response Body.Any) := do
  match idStr.toNat? with
  | none =>
    Response.badRequest |>.header! "Access-Control-Allow-Origin" "*" |>.text "invalid task id"
  | some id =>
    let cancels ← rt.cancels.atomically (return (← get))
    match cancels.find? (fun (tid, _) => tid == id) with
    | some (_, tok) =>
      tok.cancel
      Response.ok |>.header! "Access-Control-Allow-Origin" "*"
        |>.header! "Content-Type" "application/json"
        |>.text "{\"ok\":true}"
    | none =>
      let removedPending ← rt.queue.atomically do
        let q ← get
        if q.pending.any (·.id == id) then
          let r : TaskResult := {
            taskId := id, exitCode := 130, timedOut := false, cancelled := true,
            stdout := "", stderr := ""
          }
          set { q with
            pending := q.pending.filter (·.id != id)
            completed := q.completed.push r }
          return some r
        else
          return none
      match removedPending with
      | some r =>
        rt.results.atomically (modify ((r.taskId, r) :: ·))
        rt.notifyWorker
        Response.ok |>.header! "Access-Control-Allow-Origin" "*"
          |>.header! "Content-Type" "application/json"
          |>.text "{\"ok\":true}"
      | none =>
        Response.notFound |>.header! "Access-Control-Allow-Origin" "*"
          |>.text "task not found"

/-- Route a request to a handler. -/
def route (rt : RuntimeState) (req : Request Body.Stream) :
    ContextAsync (Response Body.Any) := do
  let path := toString (RequestTarget.path req.line.uri)
  if path == "/health" then
    Response.ok |>.header! "Access-Control-Allow-Origin" "*"
      |>.json "{\"ok\":true}"
  else if path == "/api/state" then
    handleState rt
  else if path == "/api/enqueue" && req.line.method == .post then
    handleEnqueue rt req
  else if path.startsWith "/api/cancel/" then
    handleCancel rt (path.drop 12 |>.toString)
  else
    Response.notFound |>.header! "Access-Control-Allow-Origin" "*" |>.text "Not Found"

/-- Runtime handed to the HTTP handler. -/
structure Runtime where
  rt : RuntimeState

instance : Handler Runtime where
  onRequest self req := route self.rt req

/-- Runtime handed to the HTTP handler. -/
structure Runtime where
  rt : RuntimeState

instance : Handler Runtime where
  onRequest self req := route self.rt req

end Server
