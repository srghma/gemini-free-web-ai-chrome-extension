module

public import Lean.Data.Json
public import LeanTea.Net.Http
public import LeanTea.Net.Server
public import LeanTea.Net.SafePath
public import Server.State

@[expose] public section

namespace Server

open Lean
open LeanTea.Net.Http
open LeanTea.Net.Server

private def withCors (resp : Response) : Response :=
  { resp with
    headers := resp.headers ++ #[
      ("Access-Control-Allow-Origin", "*"),
      ("Access-Control-Allow-Methods", "GET, OPTIONS"),
      ("Access-Control-Allow-Headers", "Content-Type")
    ] }

private def mimeTypeFor (path : String) : String :=
  if path.endsWith ".html" then "text/html; charset=utf-8"
  else if path.endsWith ".js" || path.endsWith ".mjs" then "application/javascript; charset=utf-8"
  else if path.endsWith ".css" then "text/css; charset=utf-8"
  else if path.endsWith ".json" then "application/json; charset=utf-8"
  else if path.endsWith ".svg" then "image/svg+xml"
  else if path.endsWith ".png" then "image/png"
  else if path.endsWith ".jpg" || path.endsWith ".jpeg" then "image/jpeg"
  else if path.endsWith ".ico" then "image/x-icon"
  else if path.endsWith ".woff2" then "font/woff2"
  else if path.endsWith ".woff" then "font/woff"
  else if path.endsWith ".txt" then "text/plain; charset=utf-8"
  else "application/octet-stream"

private def serveStatic (cfg : ServerConfig) (reqPath : String) : IO Response := do
  let rel := if reqPath == "/" then "index.html" else (reqPath.drop 1).toString
  let staticRoot : System.FilePath := ⟨cfg.staticDir⟩
  let tryServe (fp : System.FilePath) : IO (Option Response) := do
    if !(← fp.pathExists) || (← fp.isDir) then
      return none
    let bytes ← IO.FS.readBinFile fp
    return some {
      status := 200
      headers := #[("Content-Type", mimeTypeFor fp.toString)]
      body := bytes
    }

  match LeanTea.Net.SafePath.under cfg.staticDir rel with
  | .error _ => return Response.text 403 "Forbidden"
  | .ok safe =>
    if let some r ← tryServe ⟨safe.value⟩ then
      return r
  let fallback := staticRoot / "index.html"
  if let some r ← tryServe fallback then
    return r
  return Response.text 404 "Not Found"

def httpHandler (_rt : RuntimeState) : Handler := fun req => do
  if req.method == "OPTIONS" then
    return withCors { status := 204 }

  if req.method == "GET" && req.path == "/health" then
    return withCors (Response.json 200 (Json.mkObj [("ok", Json.bool true)]))

  if req.method == "GET" || req.method == "HEAD" then
    return ← serveStatic _rt.config req.path

  return withCors Response.notFound

end Server
