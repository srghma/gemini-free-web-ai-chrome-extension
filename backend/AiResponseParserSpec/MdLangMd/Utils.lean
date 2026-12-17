module

public import AiResponseParser

@[expose] public section

open AiResponseParser
open AiResponseParser.KnownCodeLanguages

namespace AiResponseParserSpec.MdLangMd

def lcgNext (seed : UInt64) : UInt64 :=
  seed * 6364136223846793005 + 1442695040888963407

def genCodeWithEmbeddedTicks (lang : KnownCodeLang) (seed : UInt64) : String :=
  let s1 := lcgNext seed
  let inner := if (s1 % 2 == 0) then "```bash\necho nested\n```" else "```\ninner\n```"
  let tag := s!"tag_{s1 % 97}"
  match lang.toFenceTag with
  | "lean" =>
    match s1 % 4 with
    | 0 => s!"def x := r\"{inner}\""
    | 1 => s!"def x := r#\"{inner}\"#\ndef y := 1"
    | 2 => s!"def x := r##\"{inner}\"##"
    | _ => s!"/- comment\n{inner}\n-/\ndef z := \"{inner}\""
  | "python" =>
    match s1 % 3 with
    | 0 => s!"doc = '''\n{inner}\n'''\nprint(1)"
    | 1 => s!"doc = r\"\"\"\n{inner}\n\"\"\""
    | _ => s!"# comment\ns = f\"\"\"{inner}\"\"\""
  | "bash" | "sh" | "zsh" =>
    if s1 % 2 == 0 then s!"cat <<'{tag}'\n{inner}\n{tag}"
    else s!"x='\n{inner}\n'\necho \"$x\""
  | "rust" =>
    if s1 % 2 == 0 then s!"let s = r#\"{inner}\"#;"
    else s!"/* {inner} */\nlet x = \"ok\";"
  | "javascript" | "typescript" | "bun" | "node" =>
    s!"const md = `{inner.replace "`" "\\`"}`;\n/* {inner} */"
  | "lua" =>
    s!"local s = [=[{inner}]=]\n--[[ {inner} ]]"
  | "nix" =>
    s!"let doc = ''\n{inner}\n''; in doc"
  | "cpp" =>
    s!"const char* s = R\"{tag}({inner}){tag}\";"
  | "haskell" =>
    "{- " ++ inner ++ " -}\nx = 1"
  | "ocaml" =>
    "(* " ++ inner ++ " *)\nlet s = {|" ++ inner ++ "|}"
  | _ =>
    if lang.lexSpec.tripleDoubleQuote then s!"s = \"\"\"\n{inner}\n\"\"\""
    else "x = 1"

def verifyKnownLangRoundtrip (lang : KnownCodeLang) (trials : Nat := 25) : IO Unit := do
  for i in List.range trials do
    let code := genCodeWithEmbeddedTicks lang (UInt64.ofNat (i + 1))
    let tickCount := if i % 3 == 0 then 4 else 3
    let md := wrapFenceForRoundtrip lang code tickCount
    match scanResponseTokens md.toSlice with
    | [.fence _ body true _ _] =>
      if body.trimAscii.copy != (String.trimAscii code).copy then
        throw <| IO.userError s!"roundtrip mismatch for {lang.toFenceTag} (seed {i}):\n  expected: {repr code}\n  actual:   {repr body.copy}"
    | _ =>
      throw <| IO.userError s!"expected single closed fence for {lang.toFenceTag} (seed {i})"

end AiResponseParserSpec.MdLangMd
