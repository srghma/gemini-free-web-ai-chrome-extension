module

public import Spec
public import AiResponseParserSpec.Golden.Utils
public import AiResponseParserSpec.Golden.Spec
public import AiResponseParserSpec.MdLangMd.Spec
public import AiResponseParserSpec.ToolsCodec.Spec

@[expose] public section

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
