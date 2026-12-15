import Spec
import LeanServerParserModelSpec.Golden.Utils
import LeanServerParserModelSpec.Golden.Spec
import LeanServerParserModelSpec.MdLangMd.Spec

open Spec
open LeanServerParserModelSpec.Golden
open LeanServerParserModelSpec.MdLangMd

def runTestMain (args : List String) : IO UInt32 := do
  if args.contains "--regen" then
    doRegen
    pure 0
  else
    let dirs ← enumerateGoldenDirs
    let allSpec : Spec := do
      goldenSpec dirs
      mdLangMdSpec
    Spec.runSpecAndReturnExitCode args Spec.defaultReporterBuilders allSpec

def main (args : List String) : IO UInt32 :=
  runTestMain args
