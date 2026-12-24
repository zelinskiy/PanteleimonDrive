import Bay.Protocol

namespace Bay

structure DoorNode where
  trip : UInt32
  last : Option Number
  settling : Bool
  door : DoorState
  /-- The node refused to start because its trip counter
  is at the maximum.
  It does nothing and keeps its lock coil off. -/
  halted : Bool
  deriving DecidableEq, Hashable, Repr

namespace DoorNode

def start : DoorNode :=
  { trip := 1
  , last := none
  , settling := true
  , door := .unknown
  , halted := false
  }

/-- The caller has to check `node.trip < maxCount`. -/
def reset (node : DoorNode) : DoorNode :=
  { start with trip := node.trip + 1 }

/-- The node refuses to start at the maximum trip.
Its outputs are off, as after a reset,
and it keeps the trip and stays halted for good.
The caller has to check `maxCount ≤ node.trip`. -/
def halt (node : DoorNode) : DoorNode :=
  { start with trip := node.trip, halted := true }

/-- One table step.
The settle time starts again
whenever the lock coil turns off. -/
def feed (node : DoorNode) (input : DoorInput)
    : DoorNode :=
  let next := node.door.step input
  let coilOff := node.door.lockOn && !next.lockOn
  { node with
    door := next, settling := node.settling || coilOff }

/-- `none` when the command is refused.
An accepted number is recorded
even if the table does not move. -/
def receive (node : DoorNode) (id : NodeId)
    (command : Command) : Option DoorNode :=
  if accepts ⟨id, node.trip⟩ node.last command then
    let node := { node with last := some command.number }
    match command.action with
    | .openDoor => some (node.feed .cmdOpen)
    | .closeDoor => some (node.feed .cmdClose)
    | _ => some node
  else
    none

def scan (node : DoorNode) (shut : Bool) : DoorNode :=
  match debounce node.settling shut with
  | .closed => node.feed .sensorClosed
  | .opened => node.feed .sensorOpen
  | .unknown => node

def timeout (node : DoorNode) : DoorNode :=
  node.feed .timeout

def settled (node : DoorNode) : DoorNode :=
  { node with settling := false }

def status (node : DoorNode) (id : NodeId) : Status :=
  { sender := ⟨id, node.trip⟩
  , echo := node.last
  , report := .door node.door }

end DoorNode

structure DriveNode where
  trip : UInt32
  last : Option Number
  permit : Bool
  /-- The node refused to start because its trip counter
  is at the maximum.
  It does nothing and gives no drive permit. -/
  halted : Bool
  deriving DecidableEq, Hashable, Repr

namespace DriveNode

def start : DriveNode :=
  { trip := 1
  , last := none
  , permit := false
  , halted := false
  }

/-- The caller has to check `node.trip < maxCount`. -/
def reset (node : DriveNode) : DriveNode :=
  { start with trip := node.trip + 1 }

/-- The node refuses to start at the maximum trip.
The drive permit is off, and the node stays halted.
The caller has to check `maxCount ≤ node.trip`. -/
def halt (node : DriveNode) : DriveNode :=
  { start with trip := node.trip, halted := true }

def receive (node : DriveNode) (command : Command)
    : Option DriveNode :=
  if accepts ⟨.pixhawk, node.trip⟩ node.last command then
    let node := { node with last := some command.number }
    match command.action with
    | .allowDrive => some { node with permit := true }
    | .revokeDrive => some { node with permit := false }
    | _ => some node
  else
    none

def status (node : DriveNode) (standing : Bool)
    : Status :=
  { sender := ⟨.pixhawk, node.trip⟩
  , echo := node.last
  , report := .drive node.permit standing }

end DriveNode

end Bay
