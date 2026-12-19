module

public import Std.Time

@[expose] public section

namespace AiResponseParser

/-- Minute offset bounded to `[min, max]`. -/
structure BoundedMinuteOffset (min max : Std.Time.Minute.Offset) extends Std.Time.Minute.Offset where
  isBiggerThanMin : min.val ≤ val := by decide
  isSmallerThanMax : val ≤ max.val := by decide
  deriving BEq, Repr, DecidableEq

instance {min max : Std.Time.Minute.Offset} : Hashable (BoundedMinuteOffset min max) where
  hash d := hash d.val

end AiResponseParser
