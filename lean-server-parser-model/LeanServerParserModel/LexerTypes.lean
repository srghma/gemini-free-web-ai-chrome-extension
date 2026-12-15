import LeanServerParserModel.Types

namespace LeanServerParserModel

inductive Directive where
  | cd (path : String)
  | delete (path : String)
  | write (path : String)
  | execute (timeout : String)
  | ignorePrev
  deriving Repr, BEq, Inhabited

inductive CodeSource where
  | fenced
  | codeBlockTag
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
      (timeout : String) (path : String) (closed : Bool) (raw : String)
  deriving Repr, BEq, Inhabited

structure RawToolCall where
  id : String
  name : String
  arguments : String
  basePath : JsonPath := []
  deriving Repr, BEq

structure ParsedToolCalls where
  content : String
  toolCalls : Option (List RawToolCall)
  isEmptyToolCalls : Bool := false
  deriving Repr, BEq

end LeanServerParserModel
