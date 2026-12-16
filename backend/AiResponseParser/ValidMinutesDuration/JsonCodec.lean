import JsonCodec
import AiResponseParser.ValidMinutesDuration

namespace AiResponseParser

def validMinutesDurationCodec : JsonCodec.JsonCodec ValidMinutesDuration :=
  JsonCodec.prismaticCodec "ValidMinutesDuration"
    ValidMinutesDuration.parse?
    toString
    JsonCodec.string

end AiResponseParser
