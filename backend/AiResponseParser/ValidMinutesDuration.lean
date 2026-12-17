module

@[expose] public section

namespace AiResponseParser

/-- Duration in whole minutes, bounded to [1 minute, 1440 minutes (1 day)]. -/
structure ValidMinutesDuration where
  minutes : Nat
  inRange : 1 ≤ minutes ∧ minutes ≤ 1440 := by decide
  deriving BEq, Repr, DecidableEq

def ValidMinutesDuration.ofMinutes (m : Nat) (h : 1 ≤ m ∧ m ≤ 1440 := by decide) : ValidMinutesDuration :=
  ⟨m, h⟩

def ValidMinutesDuration.ofHours (h : Nat) (hh : 1 ≤ h ∧ h ≤ 24 := by decide) : ValidMinutesDuration :=
  ⟨h * 60, by omega⟩

def ValidMinutesDuration.default1h : ValidMinutesDuration :=
  ValidMinutesDuration.ofHours 1

instance : Inhabited ValidMinutesDuration where
  default := ValidMinutesDuration.default1h

def ValidMinutesDuration.ofMinutes? (m : Nat) : Option ValidMinutesDuration :=
  if h : 1 ≤ m ∧ m ≤ 1440 then some ⟨m, h⟩ else none

/-- Parse duration strings like `"5m"`, `"1h"`, `"120s"` into `ValidMinutesDuration`.
    Enforces [1 minute, 1440 minutes]. Bare positive numbers are treated as minutes. -/
def ValidMinutesDuration.parse? (raw : String) : Option ValidMinutesDuration :=
  let t := raw.trimAscii.toString.toLower
  if t.isEmpty then none
  else if t.endsWith "h" then
    let numStr := (t.dropEnd 1).toString
    match numStr.toNat? with
    | some h => ValidMinutesDuration.ofMinutes? (h * 60)
    | none => none
  else if t.endsWith "m" then
    let numStr := (t.dropEnd 1).toString
    match numStr.toNat? with
    | some m => ValidMinutesDuration.ofMinutes? m
    | none => none
  else if t.endsWith "s" then
    let numStr := (t.dropEnd 1).toString
    match numStr.toNat? with
    | some secs =>
      if secs >= 60 then ValidMinutesDuration.ofMinutes? ((secs + 59) / 60)
      else none
    | none => none
  else
    match t.toNat? with
    | some m => ValidMinutesDuration.ofMinutes? m
    | none => none

def ValidMinutesDuration.toString (d : ValidMinutesDuration) : String :=
  if d.minutes % 60 == 0 then s!"{d.minutes / 60}h"
  else s!"{d.minutes}m"

instance : ToString ValidMinutesDuration where
  toString := ValidMinutesDuration.toString

end AiResponseParser
