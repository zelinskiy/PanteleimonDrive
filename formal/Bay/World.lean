import Bay.Protocol

namespace Bay

structure DoorBody where
  shut : Bool
  -- The lock bolt is pulled in,
  -- so the door can swing open.
  -- It stays so for a while after the coil turns off.
  boltFree : Bool
  deriving DecidableEq, Hashable, Repr

def DoorBody.latched (body : DoorBody) : Bool :=
  body.shut && !body.boltFree

structure World where
  hatch : DoorBody
  lockers : List DoorBody
  moving : Bool
  deriving DecidableEq, Hashable, Repr

namespace World

def start (lockers : Nat) : World :=
  let body : DoorBody := { shut := true, boltFree := false }
  { hatch := body
  , lockers := List.replicate lockers body
  , moving := false }

def door? (world : World) : NodeId → Option DoorBody
  | .hatch => some world.hatch
  | .locker slot => world.lockers[slot]?
  | .pixhawk => none

def setDoor (world : World) (id : NodeId)
    (body : DoorBody) : World :=
  match id with
  | .hatch => { world with hatch := body }
  | .locker slot =>
    { world with lockers := world.lockers.set slot body }
  | .pixhawk => world

end World

end Bay
