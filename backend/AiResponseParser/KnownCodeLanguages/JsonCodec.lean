import Lean.Data.Json
import Codec
import JsonCodec
import NonEmptyExtra
import AiResponseParser.KnownCodeLanguages.Types
import AiResponseParser.KnownCodeLanguages.FromFence
import AiResponseParser.KnownCodeLanguages.ToFence

namespace AiResponseParser

open KnownCodeLanguages

def executableLangCodec : JsonCodec.JsonCodec ExecutableByServerCodeLang :=
  JsonCodec.enumSum (fun s => ExecutableByServerCodeLang.fromFenceTag? s.toSlice) ExecutableByServerCodeLang.toFenceTag

def nonExecutableLangCodec : JsonCodec.JsonCodec NonExecutableByServerCodeLang :=
  JsonCodec.enumSum (fun s => NonExecutableByServerCodeLang.fromFenceTag? s.toSlice) NonExecutableByServerCodeLang.toFenceTag

def knownCodeLangCodec : JsonCodec.JsonCodec KnownCodeLang :=
  JsonCodec.enumSum (fun s => KnownCodeLang.fromFenceTag? s.toSlice) KnownCodeLang.toFenceTag

end AiResponseParser
