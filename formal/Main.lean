import Bay.Search

open Bay

def printSteps (steps : List Step) : IO Unit := do
  let mut index := 1
  for step in steps do
    IO.println s!"  {index}. {step}"
    index := index + 1

def report (outcome : Outcome) : IO Bool := do
  match outcome with
  | .safe states =>
    IO.println s!"  no violation in {states} states"
    return true
  | .violation property origin trace =>
    IO.println
      (s!"  {property} is VIOLATED, {trace.length} steps "
        ++ s!"from starting state {origin}")
    IO.println
      ("  (numbers and statuses are shown "
        ++ "in the reduced form of the search):")
    printSteps trace
    return false

def timed (search : IO Outcome) : IO Bool := do
  let began ← IO.monoMsNow
  let outcome ← search
  let passed ← report outcome
  let now ← IO.monoMsNow
  IO.println s!"  took {(now - began) / 1000} s"
  return passed

def checkAll (lockers : Nat) (limits : Limits)
    : IO Bool := do
  IO.println
    (s!"All runs with {lockers} lockers, "
      ++ s!"at most {limits.pending} pending commands "
      ++ s!"and {limits.resets} resets ...")
  (← IO.getStdout).flush
  timed (search [State.start lockers] limits)

-- Checks every run that leaves the delivery
-- at any of its steps
-- and then goes on for a bounded number of steps.
def checkAroundDelivery (states : List State)
    (limits : Limits) : IO Bool := do
  let depth := limits.depth.getD 0
  IO.println
    (s!"Up to {depth} steps away from the delivery, "
      ++ s!"at most {limits.pending} pending commands "
      ++ s!"and {limits.resets} resets ...")
  (← IO.getStdout).flush
  timed (search states limits)

def usage : String :=
  "usage: bay\n"
    ++ "         the delivery, then the default searches\n"
    ++ "       bay all LOCKERS PENDING RESETS\n"
    ++ "         every run within the limits\n"
    ++ "       bay around DEPTH PENDING RESETS\n"
    ++ "         runs that leave the delivery\n"
    ++ "         for at most DEPTH steps"

def main (args : List String) : IO UInt32 := do
  let (steps, states) ←
    match runDelivery with
    | .ok result => pure result
    | .error message =>
      IO.println
        s!"Delivery with 2 lockers: FAILED, {message}"
      return 1
  match args, args.drop 1 |>.map String.toNat? with
  | [], _ =>
    IO.println
      (s!"Delivery with 2 lockers: OK, "
        ++ s!"{steps.length} steps")
    printSteps steps
    let staleOk ←
      checkAll 1 { pending := 2, resets := 0 }
    let resetOk ←
      checkAll 1 { pending := 1, resets := 1 }
    let aroundOk ← checkAroundDelivery states
      { pending := 2, resets := 1, depth := some 5 }
    return if staleOk && resetOk && aroundOk then 0 else 1
  | "all" :: _, [some lockers, some pending, some resets] =>
    let ok ← checkAll lockers { pending, resets }
    return if ok then 0 else 1
  | "around" :: _,
    [some depth, some pending, some resets] =>
    let ok ← checkAroundDelivery states
      { pending, resets, depth := some depth }
    return if ok then 0 else 1
  | _, _ =>
    IO.println usage
    return 2
