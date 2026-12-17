module

public import Spec
public import AiResponseParserSpec.Golden.Utils

@[expose] public section

open System
open Spec

namespace AiResponseParserSpec.Golden

def goldenSpec (dirs : List (String × FilePath)) : Spec :=
  describe "golden" do
    for (name, dir) in dirs do
      it name (verifyGolden name dir)

end AiResponseParserSpec.Golden
