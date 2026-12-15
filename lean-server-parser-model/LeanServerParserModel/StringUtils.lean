-- TODO: remove?
namespace LeanServerParserModel

def isSpaceOrTab (c : Char) : Bool :=
  c == ' ' || c == '\t'

def isWsChar (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r'

def isAsciiDigit (c : Char) : Bool :=
  '0' <= c && c <= '9'

def isAsciiAlpha (c : Char) : Bool :=
  ('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z')

def isAsciiAlnum (c : Char) : Bool :=
  isAsciiAlpha c || isAsciiDigit c

def isWordChar (c : Char) : Bool :=
  isAsciiAlnum c || c == '_'

def toLowerChar (c : Char) : Char :=
  if 'A' <= c && c <= 'Z' then Char.ofNat (c.toNat + 32) else c

def toLowerAscii (s : String) : String :=
  String.ofList (s.toList.map toLowerChar)

def normalizeNewlines (s : String) : String :=
  s.replace "\r\n" "\n"

def splitLines (s : String) : List String :=
  s.splitOn "\n"

def trimLeftChars (cs : List Char) : List Char :=
  cs.dropWhile isWsChar

def trimRightChars (cs : List Char) : List Char :=
  (cs.reverse.dropWhile isWsChar).reverse

def trimStr (s : String) : String :=
  String.ofList (trimRightChars (trimLeftChars s.toList))

def trimLeftStr (s : String) : String :=
  String.ofList (trimLeftChars s.toList)

def trimRightStr (s : String) : String :=
  String.ofList (trimRightChars s.toList)

def trimSpacesOnly (s : String) : String :=
  let cs := s.toList.dropWhile isSpaceOrTab
  String.ofList (cs.reverse.dropWhile isSpaceOrTab).reverse

def eqIgnoreCase (a b : String) : Bool :=
  toLowerAscii a == toLowerAscii b

def startsWithChars (cs pfx : List Char) : Bool :=
  match pfx, cs with
  | [], _ => true
  | _, [] => false
  | p :: ps, c :: rest => p == c && startsWithChars rest ps

def startsWithCharsCI (cs pfx : List Char) : Bool :=
  match pfx, cs with
  | [], _ => true
  | _, [] => false
  | p :: ps, c :: rest => toLowerChar p == toLowerChar c && startsWithCharsCI rest ps

def startsWithCI (s pfx : String) : Bool :=
  startsWithCharsCI s.toList pfx.toList

def endsWithCharsCI (cs sfx : List Char) : Bool :=
  startsWithCharsCI cs.reverse sfx.reverse

def endsWithCI (s sfx : String) : Bool :=
  endsWithCharsCI s.toList sfx.toList

def stripPrefix? (s pfx : String) : Option String :=
  let cs := s.toList
  let ps := pfx.toList
  if startsWithChars cs ps then
    some (String.ofList (cs.drop ps.length))
  else
    none

def stripPrefixCI? (s pfx : String) : Option String :=
  let cs := s.toList
  let ps := pfx.toList
  if startsWithCharsCI cs ps then
    some (String.ofList (cs.drop ps.length))
  else
    none

def stripSuffixCI? (s sfx : String) : Option String :=
  let cs := s.toList
  let ss := sfx.toList
  if endsWithCharsCI cs ss then
    some (String.ofList (cs.take (cs.length - ss.length)))
  else
    none

def findSubstrCharsAux (hay needle : List Char) (idx : Nat) : Option Nat :=
  if startsWithChars hay needle then some idx
  else match hay with
    | [] => none
    | _ :: rest => findSubstrCharsAux rest needle (idx + 1)

def findSubstr? (hay needle : String) : Option Nat :=
  if needle.isEmpty then some 0
  else findSubstrCharsAux hay.toList needle.toList 0

def findSubstrCIAux (hay needle : List Char) (idx : Nat) : Option Nat :=
  if startsWithCharsCI hay needle then some idx
  else match hay with
    | [] => none
    | _ :: rest => findSubstrCIAux rest needle (idx + 1)

def findSubstrCI? (hay needle : String) : Option Nat :=
  if needle.isEmpty then some 0
  else findSubstrCIAux hay.toList needle.toList 0

def containsSubstr (hay needle : String) : Bool :=
  (findSubstr? hay needle).isSome

def containsSubstrCI (hay needle : String) : Bool :=
  (findSubstrCI? hay needle).isSome

def containsWord (hay word : String) : Bool :=
  let hcs := hay.toList
  let wcs := word.toList
  let rec go (prevWord : Bool) (rem : List Char) : Bool :=
    if !prevWord && startsWithChars rem wcs then
      let after := rem.drop wcs.length
      match after with
      | [] => true
      | c :: _ => if !isWordChar c then true else
        match rem with
        | [] => false
        | c0 :: r0 => go (isWordChar c0) r0
    else
      match rem with
      | [] => false
      | c0 :: r0 => go (isWordChar c0) r0
  go false hcs

def splitWs (s : String) : List String :=
  let rec go (cs cur : List Char) (acc : List String) : List String :=
    match cs with
    | [] =>
      let acc' := if cur.isEmpty then acc else String.ofList cur.reverse :: acc
      acc'.reverse
    | c :: rest =>
      if isWsChar c then
        if cur.isEmpty then go rest [] acc
        else go rest [] (String.ofList cur.reverse :: acc)
      else
        go rest (c :: cur) acc
  go s.toList [] []

def stripOuterQuotes (s : String) : String :=
  let t := trimStr s
  let cs := t.toList
  match cs with
  | '"' :: rest =>
    match rest.reverse with
    | '"' :: innerRev => trimStr (String.ofList innerRev.reverse)
    | _ => t
  | '\'' :: rest =>
    match rest.reverse with
    | '\'' :: innerRev => trimStr (String.ofList innerRev.reverse)
    | _ => t
  | _ => t

def stripMatchingQuotesOrBackticks (s : String) : String :=
  let cs := s.toList
  match cs with
  | [] => ""
  | first :: rest =>
    if first == '"' || first == '\'' || first == '`' then
      match rest.reverse with
      | last :: innerRev =>
        if last == first then String.ofList innerRev.reverse else s
      | [] => s
    else s

def joinWith (sep : String) : List String → String
  | [] => ""
  | [x] => x
  | x :: xs => x ++ sep ++ joinWith sep xs

def sliceChars (arr : Array Char) (start stop : Nat) : String :=
  let hi := Nat.min stop arr.size
  let lo := Nat.min start hi
  let rec collect (i : Nat) (acc : List Char) : List Char :=
    if i < hi then collect (i + 1) (arr[i]! :: acc)
    else acc.reverse
  String.ofList (collect lo [])

theorem length_dropWhile_le {α : Type} (p : α → Bool) :
    ∀ (xs : List α), (xs.dropWhile p).length ≤ xs.length
  | [] => Nat.le_refl 0
  | x :: xs => by
    simp only [List.dropWhile]
    split
    · exact Nat.le_trans (length_dropWhile_le p xs) (Nat.le_succ _)
    · exact Nat.le_refl _

end LeanServerParserModel
