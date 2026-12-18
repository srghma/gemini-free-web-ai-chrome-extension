module

public import AiResponseParser.ValidFilePath
public import JsonCodec.Basic

@[expose] public section

namespace AiResponseParser

def validFilePathCodec : JsonCodec.JsonCodec ValidFilePath :=
  JsonCodec.prismaticCodec "ValidFilePath"
    ValidFilePath.fromString?
    (·.path.toString)
    JsonCodec.string

end AiResponseParser
