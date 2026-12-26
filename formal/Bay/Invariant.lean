import Bay.Props

namespace Bay

/-- Everything the proof of P1 looks at for one door. -/
structure View where
  id : NodeId
  node : DoorNode
  body : DoorBody
  /-- What CC remembers about this door. -/
  link : Link
  ccTrip : UInt32
  counter : UInt32
  commands : List Command
  statuses : List Status

def State.view? (state : State) (id : NodeId)
    : Option View := do
  let node ← state.doorNode? id
  let body ← state.world.door? id
  let link ← state.cc.link? id
  some
    { id, node, body, link
    , ccTrip := state.cc.trip
    , counter := state.cc.counter
    , commands := state.commands
    , statuses := state.statuses }

/-- CC has already gone past this number:
it is from an earlier trip of CC,
or from this trip and not above the counter. -/
def Number.issued (number : Number)
    (ccTrip counter : UInt32) : Prop :=
  number.trip < ccTrip
    ∨ (number.trip = ccTrip
      ∧ number.counter ≤ counter)

namespace View

/-- CC trusts that the door is closed,
or a status on the bus would make it trust so. -/
def Trusted (view : View) : Prop :=
  view.link.belief = .closed
    ∨ ∃ status ∈ view.statuses,
      status.sender.node = view.id
        ∧ status.report = .door .closed
        ∧ status.echo.isSome = true
        ∧ status.echo = view.link.sent

/-- The door is latched, its lock coil is off,
and the node would refuse
every open command that is on the bus.
A halted node refuses every command,
whatever its number. -/
def Safe (view : View) : Prop :=
  view.body.latched = true
    ∧ view.node.door.lockOn = false
    ∧ (view.node.halted = true
      ∨ ∀ command ∈ view.commands,
        command.action = .openDoor →
        accepts ⟨view.id, view.node.trip⟩
          view.node.last command = false)

/-- The invariant for one door.
The last line is the goal:
it says more than P1, so that it survives every step.
The lines above it are what its proof needs. -/
structure Good (view : View) : Prop where
  /-- A bolt is pulled in only while the coil is on
  or the settle time runs. -/
  bolt :
    view.body.boltFree = true →
    view.node.settling = true
      ∨ view.node.door.lockOn = true
  /-- The node reports Closed only for a latched door. -/
  closed :
    view.node.door = .closed →
    view.body.latched = true
  /-- Nothing on the bus and nothing CC remembers
  is from a future trip of the node. -/
  commandTrip :
    ∀ command ∈ view.commands,
      command.dest.node = view.id →
      command.dest.trip ≤ view.node.trip
  linkTrip :
    ∀ trip, view.link.trip = some trip →
    trip ≤ view.node.trip
  statusTrip :
    ∀ status ∈ view.statuses,
      status.sender.node = view.id →
      status.sender.trip ≤ view.node.trip
  /-- The last number CC sent to this door
  is from the current trip of CC. -/
  sent :
    ∀ number, view.link.sent = some number →
    number.trip = view.ccTrip
      ∧ number.counter ≤ view.counter
  /-- No command for this door has a number
  above the last one CC sent to it. -/
  covered :
    ∀ command ∈ view.commands,
      command.dest.node = view.id →
      command.number.trip < view.ccTrip
        ∨ ∃ number, view.link.sent = some number
          ∧ command.number.trip = view.ccTrip
          ∧ command.number.counter ≤ number.counter
  /-- The node and its statuses
  know only numbers that CC has issued. -/
  last :
    ∀ number, view.node.last = some number →
    number.issued view.ccTrip view.counter
  echo :
    ∀ status ∈ view.statuses,
      status.sender.node = view.id →
      ∀ number, status.echo = some number →
      number.issued view.ccTrip view.counter
  safe : view.Trusted → view.Safe

end View

/-- The invariant of the whole system:
every door is good,
and the three lists of lockers have the same length. -/
structure Inv (lockers : Nat) (state : State) : Prop where
  bodies : state.world.lockers.length = lockers
  nodes : state.lockers.length = lockers
  links : state.cc.lockers.length = lockers
  good :
    ∀ id view, state.view? id = some view → view.Good

end Bay
