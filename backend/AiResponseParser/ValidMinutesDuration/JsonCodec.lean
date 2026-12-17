module

public import JsonCodec
public import AiResponseParser.ValidMinutesDuration

@[expose] public section

namespace AiResponseParser

def validMinutesDurationCodec : JsonCodec.JsonCodec ValidMinutesDuration :=
  JsonCodec.prismaticCodec "ValidMinutesDuration"
    ValidMinutesDuration.parse?
    toString
    JsonCodec.string

end AiResponseParser
