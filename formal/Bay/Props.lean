import Bay.System

namespace Bay

namespace State

def latched (state : State) (id : NodeId) : Bool :=
  (state.world.door? id).any (·.latched)

def lockOn (state : State) (id : NodeId) : Bool :=
  (state.doorNode? id).any (·.door.lockOn)

/-- If CC trusts that a door is closed,
the door is latched and its lock coil is off. -/
def p1 (state : State) : Bool :=
  state.doorIds.all fun id =>
    !state.cc.believes id .closed
      || (state.latched id && !state.lockOn id)

/-- P1 for the Pixhawk:
if CC trusts that the rover is stopped,
the permit is revoked and the rover stands. -/
def p1Drive (state : State) : Bool :=
  !state.cc.believes .pixhawk .stopped
    || (!state.pixhawk.permit && !state.world.moving)

/-- If the rover moves or has a drive permit,
the hatch and every locker are latched. -/
def p2 (state : State) : Bool :=
  !(state.world.moving || state.pixhawk.permit)
    || state.doorIds.all state.latched

/-- If the hatch motor runs, every locker is latched. -/
def p3 (state : State) : Bool :=
  !state.hatch.door.motorOn
    || state.doorIds.all fun id =>
      id == .hatch || state.latched id

def violated (state : State) : Option String :=
  if !state.p1
  then some "P1"
  else if !state.p1Drive
  then some "P1 for the Pixhawk"
  else if !state.p2
  then some "P2"
  else if !state.p3
  then some "P3"
  else none

end State

end Bay
