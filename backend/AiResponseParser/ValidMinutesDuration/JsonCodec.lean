module

public import AiResponseParser.ValidMinutesDuration
public import JsonCodec.Basic

@[expose] public section

namespace AiResponseParser

def validMinutesDurationCodec : JsonCodec.JsonCodec ValidMinutesDuration :=
  JsonCodec.prismaticCodec "ValidMinutesDuration"
    ValidMinutesDuration.parse?
    toString
    JsonCodec.string

end AiResponseParser
