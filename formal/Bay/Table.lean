import Bay.Node

namespace Bay

/-! The decisions of the door node as finite data.
Every table is written out by hand,
and a theorem says that it agrees
with the model function for all inputs.
`Gen.lean` prints these very tables as C. -/

namespace DoorState

/-- The number of a door state in the C enum. -/
def index : DoorState → Nat
  | .closed => 0
  | .releasing => 1
  | .opened => 2
  | .closing => 3
  | .unknown => 4

/-- All door states, in the order of `index`. -/
def all : List DoorState :=
  [.closed, .releasing, .opened, .closing, .unknown]

end DoorState

namespace DoorInput

/-- The number of a door input in the C enum. -/
def index : DoorInput → Nat
  | .cmdOpen => 0
  | .cmdClose => 1
  | .sensorClosed => 2
  | .sensorOpen => 3
  | .timeout => 4

/-- All door inputs, in the order of `index`. -/
def all : List DoorInput :=
  [ .cmdOpen
  , .cmdClose
  , .sensorClosed
  , .sensorOpen
  , .timeout
  ]

end DoorInput

/-- The number of a debounce result in the C enum. -/
def Debounced.index : Debounced → Nat
  | .unknown => 0
  | .closed => 1
  | .opened => 2

/-- The number of an action in the C enum. -/
def Action.index : Action → Nat
  | .openDoor => 0
  | .closeDoor => 1
  | .allowDrive => 2
  | .revokeDrive => 3
  | .confirm => 4

/-- All actions, in the order of `index`. -/
def Action.all : List Action :=
  [ .openDoor
  , .closeDoor
  , .allowDrive
  , .revokeDrive
  , .confirm
  ]

/-- How a command number compares with the last one. -/
inductive Cmp where
  | less
  | equal
  | greater
  deriving DecidableEq, Repr

/-- The number of a comparison in the C enum. -/
def Cmp.index : Cmp → Nat
  | .less => 0
  | .equal => 1
  | .greater => 2

/-- The comparison of two 32-bit numbers. -/
def Cmp.of (a b : UInt32) : Cmp :=
  if a < b then .less
  else if a = b then .equal
  else .greater

/-- `Cmp.of a b` is `greater` when `b` is below `a`. -/
theorem Cmp.of_greater (a b : UInt32) :
    Cmp.of a b = .greater ↔ b < a := by
  unfold Cmp.of
  by_cases h1 : a < b
  · simp [h1] <;> uomega
  · by_cases h2 : a = b
    · simp [h2] <;> uomega
    · simp [h1, h2] <;> uomega

/-- `Cmp.of a b` is `equal` when the numbers are equal. -/
theorem Cmp.of_equal (a b : UInt32) :
    Cmp.of a b = .equal ↔ a = b := by
  unfold Cmp.of
  by_cases h1 : a < b
  · simp [h1] <;> uomega
  · by_cases h2 : a = b
    · simp [h2]
    · simp [h1, h2]

/-! ## Door table -/

/-- The door table: row is the state, column is the input.
Pairs that the model does not list keep the state. -/
def stepTable : List (List DoorState) :=
  [ [.releasing, .closed, .closed, .unknown, .closed]
  , [.releasing, .releasing, .releasing, .opened, .unknown]
  , [.opened, .closing, .closed, .opened, .opened]
  , [.releasing, .closing, .closed, .closing, .unknown]
  , [.releasing, .closing, .closed, .opened, .unknown]
  ]

/-- The lock output for each door state. -/
def lockTable : List Bool :=
  [false, true, false, false, false]

/-- The motor output for each door state. -/
def motorTable : List Bool :=
  [false, false, false, true, false]

/-- Looks up the next state in `stepTable`. -/
def stepLookup (state : DoorState) (input : DoorInput)
    : DoorState :=
  (stepTable.getD state.index []).getD input.index .unknown

/-- Looks up the lock output in `lockTable`. -/
def lockLookup (state : DoorState) : Bool :=
  lockTable.getD state.index false

/-- Looks up the motor output in `motorTable`. -/
def motorLookup (state : DoorState) : Bool :=
  motorTable.getD state.index false

/-- The door table agrees with `DoorState.step`
for every state and input. -/
theorem stepLookup_eq (state : DoorState)
    (input : DoorInput) :
    stepLookup state input = state.step input := by
  cases state <;> cases input <;> rfl

/-- The lock output table agrees with `lockOn`. -/
theorem lockLookup_eq (state : DoorState) :
    lockLookup state = state.lockOn := by
  cases state <;> rfl

/-- The motor output table agrees with `motorOn`. -/
theorem motorLookup_eq (state : DoorState) :
    motorLookup state = state.motorOn := by
  cases state <;> rfl

/-! ## Debounce table -/

/-- The debounce table:
row is `settling`, column is `shut`
(false first, true second). -/
def debounceTable : List (List Debounced) :=
  [ [.opened, .closed]
  , [.opened, .unknown]
  ]

/-- Looks up the result in `debounceTable`. -/
def debounceLookup (settling shut : Bool) : Debounced :=
  (debounceTable.getD settling.toNat []).getD
    shut.toNat .unknown

/-- The debounce table agrees with `debounce`. -/
theorem debounceLookup_eq (settling shut : Bool) :
    debounceLookup settling shut
      = debounce settling shut := by
  cases settling <;> cases shut <;> rfl

/-! ## Accept table -/

/-- What the node needs to know to accept a command.
The comparisons are of the command number
with the last number, trip first, then counter.
Without a last number they are `equal`. -/
structure Facts where
  /-- The address of the command is the node's own. -/
  mine : Bool
  hasLast : Bool
  tripCmp : Cmp
  counterCmp : Cmp
  deriving DecidableEq, Repr

/-- The facts that the C code computes
from the node and the command. -/
def facts (own : Address) (last : Option Number)
    (command : Command) : Facts :=
  match last with
  | none =>
    { mine := command.dest == own
    , hasLast := false
    , tripCmp := .equal
    , counterCmp := .equal }
  | some last =>
    { mine := command.dest == own
    , hasLast := true
    , tripCmp :=
      Cmp.of command.number.trip last.trip
    , counterCmp :=
      Cmp.of command.number.counter last.counter }

/-- The accept table, indexed by
mine, has a last number, trip comparison
and counter comparison.
A command is accepted if the address is the node's own
and the node has no last number,
or the trip is newer,
or the trip is equal and the counter is newer. -/
def acceptTable : List (List (List (List Bool))) :=
  [ [ [ [ false, false, false ]
      , [ false, false, false ]
      , [ false, false, false ]
      ]
    ,       [ [ false, false, false ]
      , [ false, false, false ]
      , [ false, false, false ]
      ]
    ]
  ,     [ [ [ true, true, true ]
      , [ true, true, true ]
      , [ true, true, true ]
      ]
    ,       [ [ false, false, false ]
      , [ false, false, true ]
      , [ true, true, true ]
      ]
    ]
  ]

/-- Looks up the decision in `acceptTable`. -/
def acceptLookup (f : Facts) : Bool :=
  (((acceptTable.getD f.mine.toNat []).getD
      f.hasLast.toNat []).getD
    f.tripCmp.index []).getD f.counterCmp.index false

/-- The table, as a rule on the facts.
A step towards `acceptLookup_eq`. -/
theorem acceptLookup_spec (f : Facts) :
    acceptLookup f
      = (f.mine
        && (!f.hasLast
          || f.tripCmp == .greater
          || (f.tripCmp == .equal
            && f.counterCmp == .greater))) := by
  rcases f with ⟨mine, has, trip, counter⟩
  cases mine <;> cases has <;> cases trip <;>
    cases counter <;> rfl

/-- The accept table agrees with `accepts`
for every own address, last number and command.
It is the check of the address and number. -/
theorem acceptLookup_eq (own : Address)
    (last : Option Number) (command : Command) :
    acceptLookup (facts own last command)
      = accepts own last command := by
  rw [acceptLookup_spec]
  cases last with
  | none =>
    simp [facts, accepts, Number.newerThan]
  | some last =>
    unfold facts accepts Number.newerThan
    cases command.dest == own
    · simp
    · simp only [Bool.true_and]
      rw [Bool.eq_iff_iff]
      simp only
        [ Bool.not_true, Bool.false_or, Bool.or_eq_true
        , Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq
        , Cmp.of_greater, Cmp.of_equal, gt_iff_lt ]

/-! ## Actions -/

/-- The door input of each action.
`none` means that the node only records the number. -/
def actionTable : List (Option DoorInput) :=
  [some .cmdOpen, some .cmdClose, none, none, none]

/-- Looks up the input in `actionTable`. -/
def actionLookup (action : Action) : Option DoorInput :=
  actionTable.getD action.index none

/-! ## The operations of the node, by the tables -/

namespace DoorNode

/-- The model step `feed`, with the tables:
the next state from the door table
and `settling` set when the lock turns off. -/
def feedT (node : DoorNode) (input : DoorInput)
    : DoorNode :=
  let next := stepLookup node.door input
  let coilOff := lockLookup node.door && !lockLookup next
  { node with
    door := next, settling := node.settling || coilOff }

/-- `feedT` is `feed`. -/
theorem feedT_eq (node : DoorNode) (input : DoorInput) :
    node.feedT input = node.feed input := by
  simp [feedT, feed, stepLookup_eq, lockLookup_eq]

/-- The model function `receive`, with the tables.
The C code follows this function. -/
def receiveT (node : DoorNode) (id : NodeId)
    (command : Command) : Option DoorNode :=
  if acceptLookup
      (facts ⟨id, node.trip⟩ node.last command) then
    let node := { node with last := some command.number }
    match actionLookup command.action with
    | some input => some (node.feedT input)
    | none => some node
  else
    none

/-- `receiveT` is `receive`. -/
theorem receiveT_eq (node : DoorNode) (id : NodeId)
    (command : Command) :
    node.receiveT id command = node.receive id command := by
  unfold receiveT receive
  rw [acceptLookup_eq]
  split
  · cases command.action <;>
      simp [actionLookup, actionTable, Action.index,
        feedT_eq]
  · rfl

/-- The model function `scan`, with the tables. -/
def scanT (node : DoorNode) (shut : Bool) : DoorNode :=
  match debounceLookup node.settling shut with
  | .closed => node.feedT .sensorClosed
  | .opened => node.feedT .sensorOpen
  | .unknown => node

/-- `scanT` is `scan`. -/
theorem scanT_eq (node : DoorNode) (shut : Bool) :
    node.scanT shut = node.scan shut := by
  unfold scanT scan
  rw [debounceLookup_eq]
  generalize debounce node.settling shut = d
  cases d <;> first | rfl | exact feedT_eq _ _

/-- The restart of a node:
a reset, or a halt at the maximum trip.
It is the reset branch of `State.apply`. -/
def restart (node : DoorNode) : DoorNode :=
  if node.trip < maxCount then node.reset else node.halt

/-! ## The steps as the C code sees them
These are the node's part of the conditions of `apply`.
`none` means that the step is not possible. -/

/-- A command arrives. A halted node ignores it. -/
def tryReceive (node : DoorNode) (id : NodeId)
    (command : Command) : Option DoorNode :=
  if node.halted then none
  else node.receiveT id command

/-- The sensor is read. A halted node does not read it. -/
def tryScan (node : DoorNode) (shut : Bool)
    : Option DoorNode :=
  if node.halted then none else some (node.scanT shut)

/-- The timeout fires.
It needs the lock or the motor on. -/
def tryTimeout (node : DoorNode) : Option DoorNode :=
  if node.halted
      || !(lockLookup node.door || motorLookup node.door)
  then none
  else some (node.feedT .timeout)

/-- The settle time ends.
It needs the settle time to run. -/
def trySettled (node : DoorNode) : Option DoorNode :=
  if node.halted || !node.settling then none
  else some node.settled

/-- The status of a node. A halted node has none. -/
def tryStatus (node : DoorNode) (id : NodeId)
    : Option Status :=
  if node.halted then none else some (node.status id)

/-- The tables give the same timeout as the model. -/
theorem tryTimeout_eq (node : DoorNode) :
    node.tryTimeout
      = if node.halted
          || !(node.door.lockOn || node.door.motorOn)
        then none
        else some (node.timeout) := by
  simp [tryTimeout, timeout, feedT_eq, lockLookup_eq,
    motorLookup_eq]

end DoorNode

end Bay
