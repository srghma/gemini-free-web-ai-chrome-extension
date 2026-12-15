import Lean.Data.Json

namespace LeanServerParserModel

open Lean

inductive Directive where
  | cd (path : String)
  | delete (path : String)
  | write (path : String)
  | execute (timeout : String)
  | ignorePrev
  deriving Repr, BEq, Inhabited

inductive CodeSource where
  | fenced
  | toolCalls
  deriving Repr, BEq, Inhabited

inductive XmlKind where
  | execute
  | write
  deriving Repr, BEq, Inhabited

inductive ResponseToken where
  | proseLine (text : String)
  | directive (dir : Directive) (rawLine : String)
  | codeBlock (id : String) (source : CodeSource) (language : String) (code : String)
      (closed : Bool) (raw : String) (detectedPath : Option String)
  | xmlCommand (id : String) (kind : XmlKind) (language : String) (code : String)
      (timeout : String) (path : String) (raw : String)
  deriving Repr, BEq, Inhabited

inductive ResponseSegment where
  | prose (text : String)
  | code (language : String) (code : String) (closed : Bool) (detectedPath : Option String)
  deriving Repr, BEq, Inhabited

instance : ToJson ResponseSegment where
  toJson
    | .prose text =>
        Json.mkObj [("kind", Json.str "prose"), ("text", Json.str text)]
    | .code language code closed detectedPath =>
        Json.mkObj [
          ("kind", Json.str "code"),
          ("language", Json.str language),
          ("code", Json.str code),
          ("closed", Json.bool closed),
          ("detectedPath", match detectedPath with | some p => Json.str p | none => Json.null)
        ]

inductive ExecLang where
  | python
  | bash
  | bun
  | node
  deriving Repr, BEq, Inhabited

def ExecLang.toString : ExecLang → String
  | .python => "python"
  | .bash => "bash"
  | .bun => "bun"
  | .node => "node"

inductive CmdLang where
  | python
  | bash
  | bun
  | node
  | cd
  | writeFile
  | deleteFile
  deriving Repr, BEq, Inhabited

def CmdLang.toString : CmdLang → String
  | .python => "python"
  | .bash => "bash"
  | .bun => "bun"
  | .node => "node"
  | .cd => "cd"
  | .writeFile => "write_file"
  | .deleteFile => "delete_file"

def ExecLang.toCmdLang : ExecLang → CmdLang
  | .python => .python
  | .bash => .bash
  | .bun => .bun
  | .node => .node

instance : ToJson CmdLang where
  toJson l := Json.str l.toString

structure ParsedCommand where
  lang : CmdLang
  timeout : String
  code : String
  rawTrigger : String
  path : String
  deriving Repr, BEq, Inhabited

instance : ToJson ParsedCommand where
  toJson c :=
    Json.mkObj [
      ("lang", toJson c.lang),
      ("timeout", Json.str c.timeout),
      ("code", Json.str c.code),
      ("rawTrigger", Json.str c.rawTrigger),
      ("path", Json.str c.path)
    ]

inductive CommandParseError where
  | emptyInput
  | unterminatedFence (fenceLang : String) (partialCommands : List ParsedCommand)
  deriving Repr, BEq, Inhabited

instance : ToJson CommandParseError where
  toJson
    | .emptyInput =>
        Json.mkObj [("type", Json.str "empty-input")]
    | .unterminatedFence fenceLang partialCmds =>
        Json.mkObj [
          ("type", Json.str "unterminated-fence"),
          ("fenceLang", Json.str fenceLang),
          ("partialCommands", toJson partialCmds)
        ]

inductive CommandParseResult where
  | ok (commands : List ParsedCommand)
  | error (err : CommandParseError)
  deriving Repr, BEq, Inhabited

instance : ToJson CommandParseResult where
  toJson
    | .ok cmds => Json.mkObj [("t", Json.str "ok"), ("v", toJson cmds)]
    | .error err => Json.mkObj [("t", Json.str "error"), ("error", toJson err)]

structure FileBlock where
  index : Nat
  relativePath : String
  content : String
  language : String
  deriving Repr, BEq, Inhabited

instance : ToJson FileBlock where
  toJson f :=
    Json.mkObj [
      ("index", Json.num f.index),
      ("relativePath", Json.str f.relativePath),
      ("content", Json.str f.content),
      ("language", Json.str f.language)
    ]

structure ToolCall where
  id : String
  name : String
  arguments : String
  deriving Repr, BEq, Inhabited

structure ParsedToolCalls where
  content : String
  toolCalls : Option (List ToolCall)
  deriving Repr, BEq, Inhabited

structure TurnScriptBlock where
  language : String
  code : String
  commands : List ParsedCommand
  deriving Repr, BEq, Inhabited

structure GoldenOutput where
  explicit : CommandParseResult
  manual : List ParsedCommand
  autoExec : CommandParseResult
  files : List FileBlock
  segments : List ResponseSegment
  deriving Repr, BEq, Inhabited

instance : ToJson GoldenOutput where
  toJson g :=
    Json.mkObj [
      ("explicit", toJson g.explicit),
      ("manual", toJson g.manual),
      ("autoExec", toJson g.autoExec),
      ("files", toJson g.files),
      ("segments", toJson g.segments)
    ]

end LeanServerParserModel
