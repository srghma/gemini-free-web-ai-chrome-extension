module

public import Std.Data.HashSet
public import AiResponseParser.Types
public import AiResponseParser.StringUtils

@[expose] public section

namespace AiResponseParser

open KnownCodeLanguages

structure LangScore where
  python : Nat := 0
  bash : Nat := 0
  deriving Repr, BEq

private def bashCommands : Std.HashSet String.Slice :=
  Std.HashSet.ofArray #[
    "echo".toSlice, "cd".toSlice, "ls".toSlice, "pwd".toSlice, "mkdir".toSlice,
    "rmdir".toSlice, "rm".toSlice, "cp".toSlice, "mv".toSlice, "cat".toSlice,
    "head".toSlice, "tail".toSlice, "less".toSlice, "more".toSlice, "grep".toSlice,
    "egrep".toSlice, "fgrep".toSlice, "rg".toSlice, "fd".toSlice, "find".toSlice,
    "sed".toSlice, "awk".toSlice, "cut".toSlice, "sort".toSlice, "uniq".toSlice,
    "wc".toSlice, "tr".toSlice, "tee".toSlice, "xargs".toSlice, "chmod".toSlice,
    "chown".toSlice, "ln".toSlice, "touch".toSlice, "which".toSlice, "whereis".toSlice,
    "type".toSlice, "export".toSlice, "unset".toSlice, "source".toSlice, "alias".toSlice,
    "exit".toSlice, "true".toSlice, "false".toSlice, "test".toSlice, "printf".toSlice,
    "read".toSlice, "set".toSlice, "shopt".toSlice, "curl".toSlice, "wget".toSlice,
    "git".toSlice, "bun".toSlice, "npm".toSlice, "pnpm".toSlice, "yarn".toSlice,
    "pip".toSlice, "pip3".toSlice, "uv".toSlice, "cargo".toSlice, "rustc".toSlice,
    "lake".toSlice, "lean".toSlice, "python".toSlice, "python3".toSlice, "node".toSlice,
    "deno".toSlice, "docker".toSlice, "podman".toSlice, "just".toSlice, "make".toSlice,
    "cmake".toSlice, "tar".toSlice, "gzip".toSlice, "gunzip".toSlice, "unzip".toSlice,
    "zip".toSlice, "ps".toSlice, "kill".toSlice, "pkill".toSlice, "killall".toSlice,
    "top".toSlice, "htop".toSlice, "df".toSlice, "du".toSlice, "free".toSlice,
    "uname".toSlice, "whoami".toSlice, "id".toSlice, "date".toSlice, "sleep".toSlice,
    "watch".toSlice, "ssh".toSlice, "scp".toSlice, "rsync".toSlice,
    "systemctl".toSlice, "journalctl".toSlice, "nix".toSlice, "nix-shell".toSlice,
    "nix-build".toSlice, "nix-develop".toSlice, "gh".toSlice, "jq".toSlice,
    "yq".toSlice, "sd".toSlice, "bat".toSlice, "eza".toSlice, "zoxide".toSlice
  ]

private def bashPipeFilters : Std.HashSet String.Slice :=
  Std.HashSet.ofArray #[
    "grep".toSlice, "rg".toSlice, "head".toSlice, "tail".toSlice, "wc".toSlice,
    "sort".toSlice, "uniq".toSlice, "awk".toSlice, "sed".toSlice, "cut".toSlice,
    "tr".toSlice, "tee".toSlice, "xargs".toSlice, "jq".toSlice, "less".toSlice,
    "cat".toSlice
  ]

private def bashExecPathPrefixes : Array String.Slice := #[
  "./".toSlice, "../".toSlice, "~/".toSlice,
  "/usr/".toSlice, "/bin/".toSlice, "/sbin/".toSlice,
  "/etc/".toSlice, "/tmp/".toSlice, "/var/".toSlice,
  "/home/".toSlice, "/opt/".toSlice
]

@[inline] private def takeIdent (s : String.Slice) : Option (String.Slice × String.Slice) :=
  if h : s.startPos ≠ s.endPos then
    if isIdentStart (s.startPos.get h) then
      Id.run do
        let mut first := true
        for ⟨p, hp⟩ in s.positions do
          if first then
            first := false
          else if !isIdentCont (p.get hp) then
            return some (s.sliceTo p, s.sliceFrom p)
        return some (s, s.sliceFrom s.endPos)
    else none
  else none

private def stripEnvAssignPrefixesGo (fuel : Nat) (cur : String.Slice) : String.Slice :=
  match fuel with
  | 0 => cur
  | fuel' + 1 =>
    let cur' : String.Slice := cur.dropWhile isSpaceOrTab
    match cur'.front? with
    | some c =>
      if c.isUpper || c == '_' then
        let afterIdent : String.Slice := (cur'.drop 1).dropWhile isUpperOrDigitOrUnderscore
        match afterIdent.dropPrefix? "=" with
        | some afterEq =>
          match afterEq.front? with
          | some v =>
            if !v.isWhitespace then
              let afterVal : String.Slice := (afterEq.drop 1).dropWhile (fun (ch : Char) => !ch.isWhitespace)
              if afterVal.any Char.isWhitespace || !afterVal.isEmpty then
                let next : String.Slice := afterVal.dropWhile isSpaceOrTab
                if !next.isEmpty then
                  stripEnvAssignPrefixesGo fuel' next
                else cur'
              else cur'
            else cur'
          | none => cur'
        | none => cur'
      else cur'
    | none => cur'

@[inline] private def stripEnvAssignPrefixes (s : String.Slice) : String.Slice :=
  stripEnvAssignPrefixesGo s.utf8ByteSize s

@[inline] private def hasNonWsFront (s : String.Slice) : Bool :=
  match s.front? with
  | some c => !c.isWhitespace
  | none => false

@[inline] private def dropCmdPrefix? (line : String.Slice) (cmd : String) : Option String.Slice :=
  match line.dropPrefix? cmd with
  | some after =>
    match after.front? with
    | some c => if isSpaceOrTab c then some (after.dropWhile isSpaceOrTab) else none
    | none => none
  | none => none

private def matchesBashCommand (line : String.Slice) : Bool :=
  let s : String.Slice :=
    (dropCmdPrefix? line "sudo").getD ((dropCmdPrefix? line "env").getD line)
  let s : String.Slice := stripEnvAssignPrefixes s
  let cmd : String.Slice := s.takeWhile (fun (c : Char) => !c.isWhitespace)
  bashCommands.contains cmd

private def matchesBashPathExec (line : String.Slice) : Bool :=
  bashExecPathPrefixes.any fun pfx =>
    match line.dropPrefix? pfx with
    | some rest => hasNonWsFront rest
    | none => false

private def matchesBashBracketOrDot (line : String.Slice) : Bool :=
  line.startsWith "[ " ||
  line.startsWith "[[ " ||
  line.startsWith "[\t" ||
  line.startsWith "[[\t" ||
  match line.dropPrefix? ". " with
  | some rest => hasNonWsFront rest
  | none => false

private def matchesBashControl (line : String.Slice) : Bool :=
  let t : String.Slice := line.trimAscii
  let firstWord : String.Slice := t.takeWhile (fun (c : Char) => !c.isWhitespace && c != ';')
  let isCtrlWord :=
    firstWord == "then".toSlice || firstWord == "fi".toSlice ||
    firstWord == "esac".toSlice || firstWord == "done".toSlice
  let afterFirst : String.Slice :=
    (t.dropWhile (fun (c : Char) => !c.isWhitespace && c != ';')).trimAsciiStart
  (isCtrlWord && (afterFirst.isEmpty || afterFirst.startsWith ";")) ||
  line.contains "; then" || line.contains "; do" ||
  endsWithCI t ";then".toSlice || endsWithCI t ";do".toSlice

private def matchesBashOp (line : String.Slice) : Bool :=
  line.contains "&&" || line.contains "||" ||
  line.contains "2>&1" || line.contains "2>/dev/null" ||
  line.contains ">>" || line.contains "<<" ||
  Id.run do
    for ⟨p, hp⟩ in line.positions do
      if p.get hp == '|' then
        let after := (line.sliceFrom (p.next hp)).dropWhile isSpaceOrTab
        match takeIdent after with
        | some (w, _) =>
          if bashPipeFilters.contains w then
            return true
        | none => pure ()
    return false

private def matchesBashVar (line : String.Slice) : Bool := Id.run do
  for ⟨p, hp⟩ in line.positions do
    if p.get hp == '$' then
      let afterDollar := line.sliceFrom (p.next hp)
      match afterDollar.front? with
      | some '{' =>
        let inner := afterDollar.drop 1
        match inner.front? with
        | some c =>
          if isIdentStart c then
            let rem := (inner.drop 1).dropWhile isIdentCont
            if rem.startsWith "}" then return true
        | none => pure ()
      | some '(' =>
        if (afterDollar.drop 1).contains ')' then return true
      | some c =>
        if c == '?' || c == '#' || c == '@' || c == '*' || c.isDigit then
          return true
        else if c.isUpper || c == '_' then
          let more := (afterDollar.drop 1).takeWhile isUpperOrDigitOrUnderscore
          if !more.isEmpty then return true
      | none => pure ()
  return false

private def matchesBashAssign (line : String.Slice) : Bool :=
  match takeIdent line with
  | some (_, after) =>
    match after.dropPrefix? "=" with
    | some rhs =>
      match rhs.front? with
      | some v =>
        if v.isWhitespace then false
        else if v == '"' then (rhs.drop 1).contains '"'
        else if v == '\'' then (rhs.drop 1).contains '\''
        else true
      | none => false
    | none => false
  | none => false

private def matchesPyMain (line : String.Slice) : Bool :=
  line.contains "__name__" && line.contains "__main__" &&
  line.startsWith "if" && line.trimAscii.endsWith ":"

private def matchesPyImport (line : String.Slice) : Bool :=
  match line.dropPrefix? "import" with
  | some after =>
    match after.front? with
    | some c => isSpaceOrTab c &&
      match (after.dropWhile isSpaceOrTab).front? with
      | some d => isIdentStart d
      | none => false
    | none => false
  | none =>
    match line.dropPrefix? "from" with
    | some after =>
      match after.front? with
      | some c => isSpaceOrTab c &&
        let afterMod :=
          ((after.dropWhile isSpaceOrTab).dropWhile (fun (ch : Char) => isIdentCont ch || ch == '.')).dropWhile isSpaceOrTab
        afterMod.startsWith "import"
      | none => false
    | none => false

private def matchesPyDefClass (line : String.Slice) : Bool :=
  let s : String.Slice :=
    match line.dropPrefix? "async" with
    | some after =>
      match after.front? with
      | some c => if isSpaceOrTab c then after.dropWhile isSpaceOrTab else line
      | none => line
    | none => line
  match s.dropPrefix? "def" with
  | some after =>
    match after.front? with
    | some c => isSpaceOrTab c &&
      match takeIdent (after.dropWhile isSpaceOrTab) with
      | some (_, rem) => (rem.dropWhile isSpaceOrTab).startsWith "("
      | none => false
    | none => false
  | none =>
    match line.dropPrefix? "class" with
    | some after =>
      match after.front? with
      | some c => isSpaceOrTab c &&
        match takeIdent (after.dropWhile isSpaceOrTab) with
        | some (_, rem) =>
          let rem' := rem.dropWhile isSpaceOrTab
          rem'.startsWith ":" || rem'.startsWith "("
        | none => false
      | none => false
    | none => false

private def matchesPyBlock (line : String.Slice) : Bool :=
  let t : String.Slice := line.trimAsciiEnd
  if !t.endsWith ":" then false
  else
    (match t.dropPrefix? "if" with
     | some after =>
       match after.front? with
       | some c => c.isWhitespace && !(after.dropWhile isSpaceOrTab).startsWith "["
       | none => false
     | none => false) ||
    (match t.dropPrefix? "elif" with
     | some after => after.front?.any Char.isWhitespace
     | none => false) ||
    (match t.dropPrefix? "else" with
     | some after => (after.dropWhile isSpaceOrTab).startsWith ":"
     | none => false) ||
    (match t.dropPrefix? "while" with
     | some after => after.front?.any Char.isWhitespace
     | none => false) ||
    (match t.dropPrefix? "for" with
     | some after => after.front?.any Char.isWhitespace && containsWord t "in".toSlice
     | none => false) ||
    (match t.dropPrefix? "try" with
     | some after => (after.dropWhile isSpaceOrTab).startsWith ":"
     | none => false) ||
    (match t.dropPrefix? "except" with
     | some after => after.front?.any (fun (c : Char) => c.isWhitespace || c == ':')
     | none => false) ||
    (match t.dropPrefix? "finally" with
     | some after => (after.dropWhile isSpaceOrTab).startsWith ":"
     | none => false) ||
    (match t.dropPrefix? "with" with
     | some after => after.front?.any Char.isWhitespace && containsWord t "as".toSlice
     | none => false)

private def matchesPyPrint (line : String.Slice) : Bool := Id.run do
  let mut prevWord := false
  for ⟨p, hp⟩ in line.positions do
    if !prevWord then
      if let some after := (line.sliceFrom p).dropPrefix? "print" then
        if (after.dropWhile isSpaceOrTab).startsWith "(" then
          return true
    prevWord := isWordChar (p.get hp)
  return false

private def matchesPyAssign (line : String.Slice) : Bool :=
  match takeIdent line with
  | some (_, after) =>
    match (after.dropWhile isSpaceOrTab).dropPrefix? "=" with
    | some rhs =>
      let rhs' := rhs.dropWhile isSpaceOrTab
      match rhs'.front? with
      | some '[' | some '{' | some '"' | some '\'' => true
      | some c =>
        if c.isDigit || rhs'.startsWith "f\"" || rhs'.startsWith "f'" ||
           rhs'.startsWith "True" || rhs'.startsWith "False" || rhs'.startsWith "None" then
          true
        else
          match takeIdent rhs' with
          | some (_, afterCall) => (afterCall.dropWhile isSpaceOrTab).startsWith "("
          | none => false
      | none => false
    | none => false
  | none => false

private def detectShebang (firstLine : String.Slice) : Option ExecutableByServerCodeLang :=
  if !firstLine.startsWith "#!" then none
  else if containsSubstrCI firstLine "python".toSlice then some .python
  else if containsWord firstLine "bash".toSlice || containsWord firstLine "sh".toSlice || containsWord firstLine "zsh".toSlice ||
          containsSubstrCI firstLine "/bash".toSlice || containsSubstrCI firstLine "/sh".toSlice || containsSubstrCI firstLine "/zsh".toSlice then
    some .bash
  else none

private def tripleDoubleQuote : String := "\"\"\""
private def tripleSingleQuote : String := "'''"

private def scoreLine (line : String.Slice) (acc : LangScore) : LangScore :=
  if line.isEmpty || line.startsWith "#" then acc
  else
    let isBashCmd := matchesBashCommand line
    let isPyAssign := matchesPyAssign line
    let bashAdd :=
      (if isBashCmd then 4 else 0) +
      (if matchesBashPathExec line then 4 else 0) +
      (if matchesBashBracketOrDot line then 4 else 0) +
      (if matchesBashControl line then 4 else 0) +
      (if matchesBashOp line then 3 else 0) +
      (if matchesBashVar line then 3 else 0) +
      (if matchesBashAssign line && !isPyAssign then 2 else 0)
    let pyAdd :=
      (if matchesPyMain line then 5 else 0) +
      (if matchesPyImport line then 4 else 0) +
      (if matchesPyDefClass line then 4 else 0) +
      (if containsWord line "ailib".toSlice then 4 else 0) +
      (if matchesPyBlock line then 3 else 0) +
      (if matchesPyPrint line && !isBashCmd then 3 else 0) +
      (if isPyAssign then 2 else 0) +
      (if line.contains tripleDoubleQuote || line.contains tripleSingleQuote then 2 else 0)
    { python := acc.python + pyAdd, bash := acc.bash + bashAdd }

def detectExecLangSlice (code : String.Slice) : ExecutableByServerCodeLang := Id.run do
  let mut checkedFirst := false
  let mut score : LangScore := {}
  for rawLine in code.lines do
    let line := rawLine.trimAscii
    if !line.isEmpty then
      if !checkedFirst then
        checkedFirst := true
        if let some lang := detectShebang line then
          return lang
      score := scoreLine line score
  if score.bash > score.python then .bash else .python

@[inline] def detectExecLang (code : String) : ExecutableByServerCodeLang :=
  detectExecLangSlice code.toSlice

end AiResponseParser
