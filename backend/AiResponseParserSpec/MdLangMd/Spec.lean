import Spec
import AiResponseParserSpec.MdLangMd.Utils

open Spec
open AiResponseParser.KnownCodeLanguages

namespace AiResponseParserSpec.MdLangMd

def testedRoundtripLangs : List KnownCodeLang := [
  .lean, .python, .bash, .rust, .typescript, .javascript,
  .lua, .nix, .cpp, .haskell, .ocaml, .toml, .java
]

def mdLangMdSpec : Spec :=
  describe "md-lang-md" do
    for lang in testedRoundtripLangs do
      it lang.toFenceTag (verifyKnownLangRoundtrip lang)

end AiResponseParserSpec.MdLangMd
