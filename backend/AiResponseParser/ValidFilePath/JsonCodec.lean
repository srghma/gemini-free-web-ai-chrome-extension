module

public import JsonCodec
public import AiResponseParser.ValidFilePath

@[expose] public section

namespace AiResponseParser

def validFilePathCodec : JsonCodec.JsonCodec ValidFilePath :=
  JsonCodec.prismaticCodec "ValidFilePath"
    ValidFilePath.fromString?
    (·.path.toString)
    JsonCodec.string

end AiResponseParser
