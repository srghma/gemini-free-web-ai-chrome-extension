import JsonCodec
import AiResponseParser.ValidFilePath

namespace AiResponseParser

def validFilePathCodec : JsonCodec.JsonCodec ValidFilePath :=
  JsonCodec.prismaticCodec "ValidFilePath"
    ValidFilePath.fromString?
    (·.path.toString)
    JsonCodec.string

end AiResponseParser
