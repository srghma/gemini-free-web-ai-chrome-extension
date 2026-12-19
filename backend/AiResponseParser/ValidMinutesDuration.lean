module

public import AiResponseParser.BoundedMinuteOffset

@[expose] public section

namespace AiResponseParser
/-- Duration in whole minutes, bounded to [1 minute, 1440 minutes (1 day)]. -/
abbrev ValidMinutesDuration := BoundedMinuteOffset 1 1440

def ValidMinutesDuration.minutes (d : ValidMinutesDuration) : Nat :=
  d.val.toNat

def ValidMinutesDuration.ofMinutes (m : Nat) (h : 1 ≤ m ∧ m ≤ 1440 := by decide) : ValidMinutesDuration :=
  ⟨⟨(m : Int)⟩, Int.ofNat_le.mpr h.1, Int.ofNat_le.mpr h.2⟩

def ValidMinutesDuration.ofHours (h : Nat) (hh : 1 ≤ h ∧ h ≤ 24 := by decide) : ValidMinutesDuration :=
  ValidMinutesDuration.ofMinutes (h * 60) (by omega)

def ValidMinutesDuration.ofMinutes? (m : Nat) : Option ValidMinutesDuration :=
  if h : 1 ≤ m ∧ m ≤ 1440 then some (ValidMinutesDuration.ofMinutes m h) else none

/-- Parse whole-minute durations such as `"5m"`, `"1h"`, `"1h1m"`, and `"3h15m"`.
    Enforces [1 minute, 1440 minutes]. Bare positive numbers are treated as minutes. -/
def ValidMinutesDuration.parse? (raw : String) : Option ValidMinutesDuration :=
  let t := raw.trimAscii.toString.toLower
  if t.isEmpty then none
  else if t.contains 'h' then
    match t.splitOn "h" with
    | [hStr, rest] =>
      match hStr.toNat? with
      | none => none
      | some h =>
        if rest.isEmpty then
          ValidMinutesDuration.ofMinutes? (h * 60)
        else if rest.endsWith "m" then
          let mStr := (rest.dropEnd 1).toString
          match mStr.toNat? with
          | some m => if m < 60 then ValidMinutesDuration.ofMinutes? (h * 60 + m) else none
          | none => none
        else none
    | _ => none
  else if t.endsWith "m" then
    let numStr := (t.dropEnd 1).toString
    match numStr.toNat? with
    | some m => ValidMinutesDuration.ofMinutes? m
    | none => none
  else
    match t.toNat? with
    | some m => ValidMinutesDuration.ofMinutes? m
    | none => none

def ValidMinutesDuration.toString (d : ValidMinutesDuration) : String :=
  let m := d.minutes
  let hours := m / 60
  let mins := m % 60
  if hours == 0 then s!"{mins}m"
  else if mins == 0 then s!"{hours}h"
  else s!"{hours}h{mins}m"

instance : ToString ValidMinutesDuration where
  toString := ValidMinutesDuration.toString

end AiResponseParser
