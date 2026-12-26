import Bay.Protocol

namespace Bay

inductive Belief where
  | nothing
  | closed
  | opened
  /-- The drive permit is revoked
  and the measured speed is zero. -/
  | stopped
  deriving DecidableEq, Hashable, Repr

def Report.belief : Report → Belief
  | .door .closed => .closed
  | .door .opened => .opened
  | .drive false true => .stopped
  | _ => .nothing

/-- CC stops trusting a state at the moment
it sends a command that can change it. -/
def Action.undermines : Action → Belief → Bool
  | .openDoor, .closed => true
  | .closeDoor, .opened => true
  | .allowDrive, .stopped => true
  | _, _ => false

/-- What CC remembers about one node. -/
structure Link where
  trip : Option UInt32
  sent : Option Number
  belief : Belief
  deriving DecidableEq, Hashable, Repr

def Link.blank : Link :=
  { trip := none, sent := none, belief := .nothing }

structure CC where
  trip : UInt32
  counter : UInt32
  hatch : Link
  lockers : List Link
  pixhawk : Link
  /-- CC refused to start because its trip counter
  is at the maximum.
  It sends and receives nothing. -/
  halted : Bool
  deriving DecidableEq, Hashable, Repr

namespace CC

def start (lockers : Nat) : CC :=
  { trip := 1
  , counter := 0
  , hatch := .blank
  , lockers := List.replicate lockers .blank
  , pixhawk := .blank
  , halted := false
  }

/-- The caller has to check `cc.trip < maxCount`. -/
def reset (cc : CC) : CC :=
  { start cc.lockers.length with trip := cc.trip + 1 }

/-- CC refuses to start at the maximum trip.
It keeps what it remembers, and sends and receives
nothing from now on.
The caller has to check `maxCount ≤ cc.trip`. -/
def halt (cc : CC) : CC :=
  { cc with halted := true }

def link? (cc : CC) : NodeId → Option Link
  | .hatch => some cc.hatch
  | .locker slot => cc.lockers[slot]?
  | .pixhawk => some cc.pixhawk

def setLink (cc : CC) (id : NodeId) (link : Link)
    : CC :=
  match id with
  | .hatch => { cc with hatch := link }
  | .locker slot =>
    { cc with lockers := cc.lockers.set slot link }
  | .pixhawk => { cc with pixhawk := link }

def believes (cc : CC) (id : NodeId)
    (belief : Belief) : Bool :=
  (cc.link? id).any (·.belief == belief)

def allLockersClosed (cc : CC) : Bool :=
  cc.lockers.all (·.belief == .closed)

/-- The permission table of docs/cargo-bay-model.md,
without faulty marks and the hatch hold. -/
def allowed (cc : CC) : NodeId → Action → Bool
  | .hatch, .openDoor => cc.believes .pixhawk .stopped
  | .locker _, .openDoor =>
    cc.believes .pixhawk .stopped
      && cc.believes .hatch .opened
  | .hatch, .closeDoor => cc.allLockersClosed
  | .locker _, .closeDoor => true
  | .pixhawk, .allowDrive =>
    cc.believes .hatch .closed && cc.allLockersClosed
  | .pixhawk, .revokeDrive => true
  | _, .confirm => true
  | _, _ => false

/-- `none` when CC does not know the address of the node
yet, the action is not allowed
the counter is at its maximum or CC is halted. -/
def send (cc : CC) (id : NodeId) (action : Action)
    : Option (CC × Command) := do
  let link ← cc.link? id
  let trip ← link.trip
  guard (cc.allowed id action)
  guard (cc.counter < maxCount ∧ cc.halted = false)
  let number : Number :=
    { trip := cc.trip, counter := cc.counter + 1 }
  let belief :=
    if action.undermines link.belief
    then .nothing
    else link.belief
  let cc := { cc with counter := number.counter }
  let cc :=
    cc.setLink id { link with sent := some number, belief }
  some (cc, { dest := ⟨id, trip⟩, number, action })

/-- Any status teaches CC the address of its sender.
Only a status that echoes the last sent number
is trusted. -/
def receive (cc : CC) (status : Status) : CC :=
  match cc.link? status.sender.node with
  | none => cc
  | some link =>
    let trip := match link.trip with
      | some known => max known status.sender.trip
      | none => status.sender.trip
    let fresh :=
      status.echo.isSome && status.echo == link.sent
    let belief :=
      if fresh
      then status.report.belief
      else link.belief
    cc.setLink status.sender.node
      { link with trip := some trip, belief }

end CC

end Bay
