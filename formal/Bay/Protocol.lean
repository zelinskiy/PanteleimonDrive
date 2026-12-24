import Bay.Door

namespace Bay

inductive NodeId where
  | hatch
  | locker (slot : Nat)
  | pixhawk
  deriving DecidableEq, Hashable, Ord, Repr

instance : ToString NodeId where
  toString
    | .hatch => "hatch"
    | .locker slot => s!"locker {slot}"
    | .pixhawk => "pixhawk"

/-- The serial number of a node is its `NodeId`:
module swap is not modelled yet. -/
structure Address where
  node : NodeId
  trip : Nat
  deriving DecidableEq, Hashable, Ord, Repr

structure Number where
  trip : Nat
  counter : Nat
  deriving DecidableEq, Hashable, Ord, Repr

instance : ToString Number where
  toString number := s!"{number.trip}.{number.counter}"

def Number.newerThan (number : Number)
    : Option Number → Bool
  | none => true
  | some last =>
    number.trip > last.trip
      || (number.trip == last.trip
          && number.counter > last.counter)

inductive Action where
  | openDoor
  | closeDoor
  | allowDrive
  | revokeDrive
  | confirm
  deriving DecidableEq, Hashable, Ord, Repr

instance : ToString Action where
  toString
    | .openDoor => "open"
    | .closeDoor => "close"
    | .allowDrive => "allow"
    | .revokeDrive => "revoke"
    | .confirm => "confirm"

structure Command where
  dest : Address
  number : Number
  action : Action
  deriving DecidableEq, Hashable, Ord, Repr

inductive Report where
  | door (state : DoorState)
  | drive (permit standing : Bool)
  deriving DecidableEq, Hashable, Ord, Repr

structure Status where
  sender : Address
  echo : Option Number
  report : Report
  deriving DecidableEq, Hashable, Ord, Repr

def accepts (own : Address) (last : Option Number)
    (command : Command) : Bool :=
  command.dest == own && command.number.newerThan last

end Bay
