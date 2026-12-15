import Spec
import LeanServerParserModelSpec.Golden.Utils

open System
open Spec

namespace LeanServerParserModelSpec.Golden

def goldenSpec (dirs : List (String × FilePath)) : Spec :=
  describe "golden" do
    for (name, dir) in dirs do
      it name (verifyGolden name dir)

end LeanServerParserModelSpec.Golden
