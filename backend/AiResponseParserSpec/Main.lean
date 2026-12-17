import Spec
import AiResponseParserSpec.Golden.Utils
import AiResponseParserSpec.Golden.Spec
import AiResponseParserSpec.MdLangMd.Spec
import AiResponseParserSpec.ToolsCodec.Spec

open Spec
open AiResponseParserSpec.Golden
open AiResponseParserSpec.MdLangMd
open AiResponseParserSpec.ToolsCodecSpec

def runTestMain (args : List String) : IO UInt32 := do
  if args.contains "--regen" then
    doRegen
    pure 0
  else
    let dirs ← enumerateGoldenDirs
    let allSpec : Spec := do
      goldenSpec dirs
      mdLangMdSpec
      toolsCodecSpec
    Spec.runSpecAndReturnExitCode args Spec.defaultReporterBuilders allSpec

def main (args : List String) : IO UInt32 :=
  runTestMain args
