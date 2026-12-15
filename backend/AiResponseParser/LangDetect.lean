import LeanServerParserModel.Types
import LeanServerParserModel.StringUtils

namespace LeanServerParserModel

structure LangScore where
  python : Nat := 0
  bash : Nat := 0
  deriving Repr, BEq

private def bashCommands : List String := [
  "echo", "cd", "ls", "pwd", "mkdir", "rmdir", "rm", "cp", "mv", "cat",
  "head", "tail", "less", "more", "grep", "egrep", "fgrep", "rg", "fd", "find",
  "sed", "awk", "cut", "sort", "uniq", "wc", "tr", "tee", "xargs", "chmod",
  "chown", "ln", "touch", "which", "whereis", "type", "export", "unset",
  "source", "alias", "exit", "true", "false", "test", "printf", "read", "set",
  "shopt", "curl", "wget", "git", "bun", "npm", "pnpm", "yarn", "pip", "pip3",
  "uv", "cargo", "rustc", "lake", "lean", "python", "python3", "node", "deno",
  "docker", "podman", "just", "make", "cmake", "tar", "gzip", "gunzip", "unzip",
  "zip", "ps", "kill", "pkill", "killall", "top", "htop", "df", "du", "free",
  "uname", "whoami", "id", "date", "sleep", "watch", "ssh", "scp", "rsync",
  "systemctl", "journalctl", "nix", "nix-shell", "nix-build", "nix-develop",
  "gh", "jq", "yq", "sd", "bat", "eza", "zoxide"
]

private def bashPipeFilters : List String := [
  "grep", "rg", "head", "tail", "wc", "sort", "uniq", "awk", "sed",
  "cut", "tr", "tee", "xargs", "jq", "less", "cat"
]

private def isUpperOrDigitOrUnderscore (c : Char) : Bool :=
  ('A' <= c && c <= 'Z') || isAsciiDigit c || c == '_'

private def isIdentStart (c : Char) : Bool :=
  isAsciiAlpha c || c == '_'

private def isIdentCont (c : Char) : Bool :=
  isAsciiAlnum c || c == '_'

private def takeIdent (cs : List Char) : Option (String × List Char) :=
  match cs with
  | c :: rest =>
    if isIdentStart c then
      let more := rest.takeWhile isIdentCont
      let rem := rest.dropWhile isIdentCont
      some (String.ofList (c :: more), rem)
    else none
  | [] => none

private def stripEnvAssignPrefixesGo (cur : List Char) : List Char :=
  let cur' := cur.dropWhile isSpaceOrTab
  match hcur : cur' with
  | c :: rest =>
    if ('A' <= c && c <= 'Z') || c == '_' then
      let afterIdent := rest.dropWhile isUpperOrDigitOrUnderscore
      match hident : afterIdent with
      | '=' :: v :: vrest =>
        if !isWsChar v then
          let afterVal := vrest.dropWhile (fun ch => !isWsChar ch)
          if afterVal.any isWsChar || !afterVal.isEmpty then
            let next := afterVal.dropWhile isSpaceOrTab
            if !next.isEmpty then
              have h1 : next.length ≤ afterVal.length := length_dropWhile_le _ _
              have h2 : afterVal.length ≤ vrest.length := length_dropWhile_le _ _
              have h3 : vrest.length + 2 = afterIdent.length := by simp [hident]
              have h4 : afterIdent.length ≤ rest.length := length_dropWhile_le _ _
              have h5 : rest.length + 1 = cur'.length := by simp [hcur]
              have h6 : cur'.length ≤ cur.length := length_dropWhile_le _ _
              have hdec : next.length < cur.length := by omega
              stripEnvAssignPrefixesGo next
            else cur'
          else cur'
        else cur'
      | _ => cur'
    else cur'
  | [] => cur'
termination_by cur.length
decreasing_by
  exact hdec

private def stripEnvAssignPrefixes (cs : List Char) : List Char :=
  stripEnvAssignPrefixesGo cs

private def matchesBashCommand (line : String) : Bool :=
  let cs := line.toList
  let cs :=
    if startsWithChars cs "sudo".toList then
      match cs.drop 4 with
      | c :: rest => if isSpaceOrTab c then rest.dropWhile isSpaceOrTab else cs
      | [] => cs
    else if startsWithChars cs "env".toList then
      match cs.drop 3 with
      | c :: rest => if isSpaceOrTab c then rest.dropWhile isSpaceOrTab else cs
      | [] => cs
    else cs
  let cs := stripEnvAssignPrefixes cs
  let cmdChars := cs.takeWhile (fun c => !isWsChar c)
  let cmd := String.ofList cmdChars
  bashCommands.contains cmd

private def matchesBashPathExec (line : String) : Bool :=
  let cs := line.toList
  let hasNonWsAfter (rest : List Char) : Bool :=
    match rest with
    | c :: _ => !isWsChar c
    | [] => false
  if startsWithChars cs "./".toList then hasNonWsAfter (cs.drop 2)
  else if startsWithChars cs "../".toList then hasNonWsAfter (cs.drop 3)
  else if startsWithChars cs "~/".toList then hasNonWsAfter (cs.drop 2)
  else
    let prefixes := ["/usr/", "/bin/", "/sbin/", "/etc/", "/tmp/", "/var/", "/home/", "/opt/"]
    prefixes.any fun pfx =>
      if startsWithChars cs pfx.toList then hasNonWsAfter (cs.drop pfx.length) else false

private def matchesBashBracketOrDot (line : String) : Bool :=
  let cs := line.toList
  startsWithChars cs "[ ".toList ||
  startsWithChars cs "[[ ".toList ||
  startsWithChars cs "[\t".toList ||
  startsWithChars cs "[[\t".toList ||
  (startsWithChars cs ". ".toList &&
    match cs.drop 2 with
    | c :: _ => !isWsChar c
    | [] => false)

private def matchesBashControl (line : String) : Bool :=
  let t := trimStr line
  let isCtrlWord (w : String) : Bool :=
    w == "then" || w == "fi" || w == "esac" || w == "done"
  let firstWord := String.ofList (t.toList.takeWhile (fun c => !isWsChar c && c != ';'))
  let afterFirst := trimLeftStr (String.ofList (t.toList.drop firstWord.length))
  (isCtrlWord firstWord && (afterFirst.isEmpty || afterFirst.startsWith ";")) ||
  containsSubstr line "; then" || containsSubstr line "; do" ||
  endsWithCI t ";then" || endsWithCI t ";do"

private def matchesBashOp (line : String) : Bool :=
  containsSubstr line "&&" || containsSubstr line "||" ||
  containsSubstr line "2>&1" || containsSubstr line "2>/dev/null" ||
  containsSubstr line ">>" || containsSubstr line "<<" ||
  let rec hasPipeFilter (cs : List Char) : Bool :=
    match cs with
    | [] => false
    | '|' :: rest =>
      let after := rest.dropWhile isSpaceOrTab
      match takeIdent after with
      | some (w, _) => if bashPipeFilters.contains w then true else hasPipeFilter rest
      | none => hasPipeFilter rest
    | _ :: rest => hasPipeFilter rest
  hasPipeFilter line.toList

private def matchesBashVar (line : String) : Bool :=
  let rec go (cs : List Char) : Bool :=
    match cs with
    | [] => false
    | '$' :: '{' :: c :: rest =>
      if isIdentStart c then
        let rem := rest.dropWhile isIdentCont
        match rem with
        | '}' :: _ => true
        | _ => go rest
      else go rest
    | '$' :: '(' :: rest =>
      if rest.any (· == ')') then true else go rest
    | '$' :: c :: rest =>
      if c == '?' || c == '#' || c == '@' || c == '*' || isAsciiDigit c then true
      else if ('A' <= c && c <= 'Z') || c == '_' then
        let more := rest.takeWhile isUpperOrDigitOrUnderscore
        if more.length >= 1 then true else go rest
      else go rest
    | _ :: rest => go rest
  go line.toList

private def matchesBashAssign (line : String) : Bool :=
  match takeIdent line.toList with
  | some (_, '=' :: v :: rest) =>
    if isWsChar v then false
    else if v == '"' then
      rest.any (· == '"')
    else if v == '\'' then
      rest.any (· == '\'')
    else true
  | _ => false

private def matchesPyMain (line : String) : Bool :=
  containsSubstr line "__name__" && containsSubstr line "__main__" &&
  startsWithChars line.toList "if".toList && (trimStr line).endsWith ":"

private def matchesPyImport (line : String) : Bool :=
  let cs := line.toList
  if startsWithChars cs "import".toList then
    match cs.drop 6 with
    | c :: rest => isSpaceOrTab c &&
      match rest.dropWhile isSpaceOrTab with
      | d :: _ => isIdentStart d
      | [] => false
    | [] => false
  else if startsWithChars cs "from".toList then
    match cs.drop 4 with
    | c :: rest => isSpaceOrTab c &&
      let modRest := (rest.dropWhile isSpaceOrTab).dropWhile (fun ch => isIdentCont ch || ch == '.')
      let afterMod := modRest.dropWhile isSpaceOrTab
      startsWithChars afterMod "import".toList
    | [] => false
  else false

private def matchesPyDefClass (line : String) : Bool :=
  let cs := line.toList
  let cs' :=
    if startsWithChars cs "async".toList then
      match cs.drop 5 with
      | c :: rest => if isSpaceOrTab c then rest.dropWhile isSpaceOrTab else cs
      | [] => cs
    else cs
  if startsWithChars cs' "def".toList then
    match cs'.drop 3 with
    | c :: rest => isSpaceOrTab c &&
      match takeIdent (rest.dropWhile isSpaceOrTab) with
      | some (_, after) =>
        match after.dropWhile isSpaceOrTab with
        | '(' :: _ => true
        | _ => false
      | none => false
    | [] => false
  else if startsWithChars cs "class".toList then
    match cs.drop 5 with
    | c :: rest => isSpaceOrTab c &&
      match takeIdent (rest.dropWhile isSpaceOrTab) with
      | some (_, after) =>
        match after.dropWhile isSpaceOrTab with
        | ':' :: _ => true
        | '(' :: _ => true
        | _ => false
      | none => false
    | [] => false
  else false

private def matchesPyBlock (line : String) : Bool :=
  let t := trimRightStr line
  if !t.endsWith ":" then false
  else
    let cs := t.toList
    (startsWithChars cs "if".toList &&
      match cs.drop 2 with
      | c :: rest => isWsChar c && !(rest.dropWhile isSpaceOrTab).head?.any (· == '[')
      | [] => false) ||
    (startsWithChars cs "elif".toList && (cs.drop 4).head?.any isWsChar) ||
    (startsWithChars cs "else".toList &&
      match (cs.drop 4).dropWhile isSpaceOrTab with
      | ':' :: _ => true
      | _ => false) ||
    (startsWithChars cs "while".toList && (cs.drop 5).head?.any isWsChar) ||
    (startsWithChars cs "for".toList && (cs.drop 3).head?.any isWsChar && containsWord t "in") ||
    (startsWithChars cs "try".toList &&
      match (cs.drop 3).dropWhile isSpaceOrTab with
      | ':' :: _ => true
      | _ => false) ||
    (startsWithChars cs "except".toList && (cs.drop 6).head?.any (fun c => isWsChar c || c == ':')) ||
    (startsWithChars cs "finally".toList &&
      match (cs.drop 7).dropWhile isSpaceOrTab with
      | ':' :: _ => true
      | _ => false) ||
    (startsWithChars cs "with".toList && (cs.drop 4).head?.any isWsChar && containsWord t "as")

private def matchesPyPrint (line : String) : Bool :=
  let rec go (prevWord : Bool) (cs : List Char) : Bool :=
    if !prevWord && startsWithChars cs "print".toList then
      match (cs.drop 5).dropWhile isSpaceOrTab with
      | '(' :: _ => true
      | _ => match cs with | [] => false | c :: r => go (isWordChar c) r
    else
      match cs with
      | [] => false
      | c :: r => go (isWordChar c) r
  go false line.toList

private def matchesPyAssign (line : String) : Bool :=
  match takeIdent line.toList with
  | some (_, after) =>
    match after.dropWhile isSpaceOrTab with
    | '=' :: rhs =>
      let rhs' := rhs.dropWhile isSpaceOrTab
      match rhs' with
      | '[' :: _ => true
      | '{' :: _ => true
      | '"' :: _ => true
      | '\'' :: _ => true
      | 'f' :: '"' :: _ => true
      | 'f' :: '\'' :: _ => true
      | c :: _ =>
        if isAsciiDigit c then true
        else if startsWithChars rhs' "True".toList || startsWithChars rhs' "False".toList || startsWithChars rhs' "None".toList then
          true
        else
          match takeIdent rhs' with
          | some (_, afterCall) =>
            match afterCall.dropWhile isSpaceOrTab with
            | '(' :: _ => true
            | _ => false
          | none => false
      | [] => false
    | _ => false
  | none => false

private def detectShebang (firstLine : String) : Option ExecLang :=
  if !firstLine.startsWith "#!" then none
  else if containsSubstrCI firstLine "python" then some .python
  else if containsWord firstLine "bash" || containsWord firstLine "sh" || containsWord firstLine "zsh" ||
          containsSubstrCI firstLine "/bash" || containsSubstrCI firstLine "/sh" || containsSubstrCI firstLine "/zsh" then
    some .bash
  else none

private def tripleDoubleQuote : String := String.ofList ['"', '"', '"']
private def tripleSingleQuote : String := String.ofList ['\'', '\'', '\'']

private def scoreLine (acc : LangScore) (rawLine : String) : LangScore :=
  let line := trimStr rawLine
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
      (if containsWord line "ailib" then 4 else 0) +
      (if matchesPyBlock line then 3 else 0) +
      (if matchesPyPrint line && !isBashCmd then 3 else 0) +
      (if isPyAssign then 2 else 0) +
      (if containsSubstr line tripleDoubleQuote || containsSubstr line tripleSingleQuote then 2 else 0)
    { python := acc.python + pyAdd, bash := acc.bash + bashAdd }

def detectExecLang (code : String) : ExecLang :=
  let lines := splitLines (normalizeNewlines code)
  let firstNonEmpty :=
    match lines.find? (fun l => !(trimStr l).isEmpty) with
    | some l => trimStr l
    | none => ""
  match detectShebang firstNonEmpty with
  | some lang => lang
  | none =>
    let total := lines.foldl scoreLine {}
    if total.bash > total.python then .bash else .python

end LeanServerParserModel
