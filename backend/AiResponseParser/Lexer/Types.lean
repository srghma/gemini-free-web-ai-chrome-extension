import LeanServerParserModel.KnownCodeLanguages.Types

namespace LeanServerParserModel.Lexer

open LeanServerParserModel.KnownCodeLanguages

/-- Byte offsets in the `\n`-normalized input string. -/
structure Span where
  startByte : Nat
  stopByte : Nat
  deriving Repr, BEq, Inhabited

/-- Line or self-contained XML directives without a multi-line body. -/
inductive Directive where
  | cd (path : String)
  | delete (path : String)
  | write (path : String)
  | execute (timeout? : Option String)
  | ignorePrev
  deriving Repr, BEq, Inhabited

/-- Attribute parsed from a fence info line or XML opening tag. -/
structure TagAttr where
  key? : Option String
  value : String
  deriving Repr, BEq, Inhabited

/-- Parsed fence header from ```` ```[info] ```` or ```` ````[info] ````. -/
structure FenceInfo where
  tickCount : Nat
  rawInfo : String
  langToken? : Option String
  knownLang? : Option KnownCodeLang
  attrs : List TagAttr
  deriving Repr, BEq, Inhabited

/-- How an XML command / tool-call block terminated. -/
inductive XmlTermination where
  | closed
  | interrupted
  | eof
  deriving Repr, BEq, Inhabited

/-- XML command tag header (`<EXECUTE ...>`, `<WRITE ...>`, `<CodeBlock ...>`). -/
inductive XmlBlockKind where
  | execute (attrs : List TagAttr)
  | write (path : String)
  | codeBlock (attrs : List TagAttr)
  deriving Repr, BEq, Inhabited

/-- Body of an XML command tag, preserving whether an inner fence was present. -/
inductive XmlBody where
  | raw (text : String)
  | fenced (info : FenceInfo) (code : String)
  deriving Repr, BEq, Inhabited

/-- Supported XML / DSML tool-call dialects. -/
inductive XmlToolDialect where
  | anthropic          -- <function_calls> / <invoke> / <parameter>
  | anthropicAntml     -- <antml:function_calls> / <antml:invoke> / <antml:parameter>
  | anthropicInvoke    -- standalone <invoke> / <function> / <tool>
  | anthropicToolUse   -- <tool_use><name>...</name><input>...</input></tool_use>
  | deepseekDsml       -- <｜｜DSML｜｜ calls> / <｜｜DSML｜｜ invoke> / <｜｜DSML｜｜ parameter>
  | deepseekToolSep    -- DeepSeek V3/V3.1 function<|tool_sep|>NAME / <｜tool_calls_begin｜>...
  deriving Repr, BEq, Inhabited

structure XmlToolParam where
  name : String
  value : String
  attrs : List TagAttr := []
  deriving Repr, BEq, Inhabited

structure XmlToolInvoke where
  name : String
  params : List XmlToolParam := []
  rawArgsJson? : Option String := none
  deriving Repr, BEq, Inhabited

/-- Syntactic token emitted by `Lexer.lean` via `ParseIt`. -/
inductive ResponseToken where
  /-- Contiguous prose span (adjacent prose spans merge into one `.markdown` segment). -/
  | prose (text : String) (span : Span)
  /-- Line directive (`CD`, `DELETE`, `WRITE [TO]`, `EXECUTE[(timeout=...)]`, `IGNORE_PREV`)
      or single-tag XML directive (`<CD>...</CD>`, `<DELETE>...</DELETE>`). -/
  | directive (dir : Directive) (raw : String) (span : Span)
  /-- Fenced block ```` ```...``` ```` (multiline or single-line inline ```` ```foo``` ````). -/
  | fence (info : FenceInfo) (body : String) (closed : Bool) (raw : String) (span : Span)
  /-- `<EXECUTE ...>`, `<WRITE ...>`, or `<CodeBlock ...>` tag. -/
  | xmlBlock (kind : XmlBlockKind) (body : XmlBody) (termination : XmlTermination)
      (raw : String) (span : Span)
  /-- XML or DeepSeek `<|tool_sep|>` tool calls. -/
  | xmlToolCalls (dialect : XmlToolDialect) (invokes : List XmlToolInvoke)
      (closed : Bool) (raw : String) (span : Span)
  /-- `tool_calls[:]
{...}|[...]` (`explicitHeader = true`) or bare top-level `{...}|[...]`
      (`explicitHeader = false`, which `CommandParser` falls back to `.markdown` if not valid tool calls). -/
  | jsonCandidate (explicitHeader : Bool) (jsonText : String) (raw : String) (span : Span)
  deriving Repr, BEq, Inhabited

end LeanServerParserModel.Lexer
