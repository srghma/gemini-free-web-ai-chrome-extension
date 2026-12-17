module

@[expose] public section

namespace Server

/-- Pure sliding-window (60s) per-tab rate limiter. -/
structure RateLimiterState where
  timestampsByTab : List (String × Array Nat) := []
  deriving Repr, Inhabited

def RateLimiterState.pruneWindow (st : RateLimiterState) (tabId : String) (nowMs : Nat)
    (windowMs : Nat := 60000) : Array Nat :=
  let prev := (st.timestampsByTab.find? (fun p => p.1 == tabId)).map (·.2) |>.getD #[]
  prev.filter (fun ts => nowMs - ts < windowMs)

/-- Attempt to record one outgoing AI request for `tabId`.
    `maxRpm == 0` disables throttling. Returns `(allowed, nextState)`. -/
def RateLimiterState.tryConsume (st : RateLimiterState) (tabId : String) (maxRpm : Nat)
    (nowMs : Nat) (windowMs : Nat := 60000) : Bool × RateLimiterState :=
  if maxRpm == 0 then
    (true, st)
  else
    let active := st.pruneWindow tabId nowMs windowMs
    if active.size >= maxRpm then
      (false, { timestampsByTab := (tabId, active) :: st.timestampsByTab.filter (·.1 != tabId) })
    else
      let updated := active.push nowMs
      (true, { timestampsByTab := (tabId, updated) :: st.timestampsByTab.filter (·.1 != tabId) })

/-- Milliseconds until the oldest slot in the window expires (0 if allowed immediately). -/
def RateLimiterState.waitMs (st : RateLimiterState) (tabId : String) (maxRpm : Nat)
    (nowMs : Nat) (windowMs : Nat := 60000) : Nat :=
  if maxRpm == 0 then 0
  else
    let active := st.pruneWindow tabId nowMs windowMs
    if active.size < maxRpm then 0
    else
      match active[0]? with
      | some oldest =>
        let expiresAt := oldest + windowMs
        if expiresAt > nowMs then expiresAt - nowMs else 0
      | none => 0

end Server
