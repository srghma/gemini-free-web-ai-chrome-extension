module

public import AiResponseParser.ValidMinutesDuration
public import JsonCodec.Basic

@[expose] public section

namespace AiResponseParser

def validMinutesDurationCodec : JsonCodec.JsonCodec ValidMinutesDuration :=
  Codec.codec'
    (fun j => match j with
      | .num n =>
        if n.exponent == 0 then
          match ValidMinutesDuration.ofMinutes? n.mantissa.toNat with
          | some duration => .ok duration
          | none => .error (.named "InvalidTimeout" (.unexpectedValue j))
        else .error (.named "InvalidTimeout" (.unexpectedValue j))
      | _ => .error (.named "InvalidTimeout" (.unexpectedValue j)))
    (fun duration => .num ⟨Int.ofNat duration.minutes, 0⟩)

end AiResponseParser
