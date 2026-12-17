module

public import Spec
public import AiResponseParserSpec.MdLangMd.Utils

@[expose] public section

open Spec
open AiResponseParser.KnownCodeLanguages

namespace AiResponseParserSpec.MdLangMd

def testedRoundtripLangs : List KnownCodeLang := [
  .nonExecutable .lean,
  .executable .python,
  .executable .bash,
  .nonExecutable .rust,
  .executable .typescript,
  .executable .javascript,
  .nonExecutable .lua,
  .nonExecutable .nix,
  .nonExecutable .cpp,
  .nonExecutable .haskell,
  .nonExecutable .ocaml,
  .nonExecutable .toml,
  .nonExecutable .java
]

def mdLangMdSpec : Spec :=
  describe "md-lang-md" do
    for lang in testedRoundtripLangs do
      it lang.toFenceTag (verifyKnownLangRoundtrip lang)

end AiResponseParserSpec.MdLangMd
