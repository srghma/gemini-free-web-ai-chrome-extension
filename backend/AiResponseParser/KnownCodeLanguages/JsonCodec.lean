module

public import Lean.Data.Json
public import Codec
public import JsonCodec
public import NonEmptyExtra
public import AiResponseParser.KnownCodeLanguages.Types
public import AiResponseParser.KnownCodeLanguages.FromFence
public import AiResponseParser.KnownCodeLanguages.ToFence

@[expose] public section

namespace AiResponseParser

open KnownCodeLanguages

def executableLangCodec : JsonCodec.JsonCodec ExecutableByServerCodeLang :=
  JsonCodec.enumSum (fun s => ExecutableByServerCodeLang.fromFenceTag? s.toSlice) ExecutableByServerCodeLang.toFenceTag

def nonExecutableLangCodec : JsonCodec.JsonCodec NonExecutableByServerCodeLang :=
  JsonCodec.enumSum (fun s => NonExecutableByServerCodeLang.fromFenceTag? s.toSlice) NonExecutableByServerCodeLang.toFenceTag

def knownCodeLangCodec : JsonCodec.JsonCodec KnownCodeLang :=
  JsonCodec.enumSum (fun s => KnownCodeLang.fromFenceTag? s.toSlice) KnownCodeLang.toFenceTag

end AiResponseParser
