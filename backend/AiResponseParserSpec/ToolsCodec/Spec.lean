module

public import Spec
public import Lean.Data.Json
public import AiResponseParser.ToolsCodec
public import AiResponseParser.ToolCallMapper

@[expose] public section

open Spec
open Lean
open AiResponseParser
open AiResponseParser.ToolsCodec

namespace AiResponseParserSpec.ToolsCodecSpec

def assertTrue (msg : String) (cond : Bool) : IO Unit := do
  if !cond then throw <| IO.userError msg

def hasUniqueNamesAndAliases : Bool :=
  let allNames := allTools.foldl (fun acc s => acc ++ (s.name :: s.aliases)) []
  let dedup := allNames.foldl (fun acc n => if acc.contains n then acc else n :: acc) []
  allNames.length == dedup.length

def validGoogleDecl (j : Json) : Bool :=
  match j.getObjVal? "name", j.getObjVal? "description", j.getObjVal? "parameters" with
  | .ok (.str n), .ok (.str d), .ok params =>
    !n.isEmpty && !d.isEmpty &&
    (match params.getObjVal? "type" with | .ok (.str "OBJECT") => true | _ => false)
  | _, _, _ => false

def decodeOk (name : String) (argsJson : String) : Bool :=
  match Json.parse argsJson with
  | .error _ => false
  | .ok args =>
    match toolCallToEntry (ValidMinutesDuration.ofHours 1) { name := name.toSlice, args } with
    | .ok _ => true
    | .error _ => false

def toolsCodecSpec : Spec :=
  describe "tools-codec" do
    it "has unique tool names and aliases" <|
      assertTrue "duplicate tool name or alias" hasUniqueNamesAndAliases
    it "generates valid Google AI function declarations for all tools" <|
      let decls := googleAiFunctionDeclarations
      assertTrue "invalid or mismatched Google AI declarations"
        (decls.size == allTools.length && decls.all validGoogleDecl)
    it "decodes bash via alias" <|
      assertTrue "bash alias decode failed"
        (decodeOk "run_command" "{\"command\":\"echo hi\"}")
    it "decodes write_file" <|
      assertTrue "write_file decode failed"
        (decodeOk "write_file" "{\"file_path\":\"a.txt\",\"content\":\"hello\"}")
    it "decodes read_file with limit" <|
      assertTrue "read_file decode failed"
        (decodeOk "read_file" "{\"path\":\"a.txt\",\"offset\":5,\"limit\":10}")
    it "decodes edit_file with replace_all" <|
      assertTrue "edit_file decode failed"
        (decodeOk "edit_file" "{\"path\":\"a.txt\",\"old_string\":\"a\",\"new_string\":\"b\",\"replace_all\":true}")
    it "decodes grep with pattern and rg fallback" <|
      assertTrue "grep decode failed"
        (decodeOk "grep" "{\"pattern\":\"foo\",\"path\":\"src\"}" &&
         decodeOk "grep" "{\"args\":[\"foo\",\"src\"]}")
    it "decodes rg with args and pattern fallback" <|
      assertTrue "rg decode failed"
        (decodeOk "rg" "{\"args\":[\"foo\",\"src\"]}" &&
         decodeOk "rg" "{\"pattern\":\"foo\"}")
    it "decodes lean_lsp with object arguments" <|
      assertTrue "lean_lsp decode failed"
        (decodeOk "lean_lsp" "{\"tool\":\"lean_goals\",\"arguments\":{\"line\":10}}")

end AiResponseParserSpec.ToolsCodecSpec
