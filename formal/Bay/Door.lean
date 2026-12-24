namespace Bay

inductive DoorState where
  | closed
  | releasing
  | opened
  | closing
  | unknown
  deriving DecidableEq, Hashable, Ord, Repr

instance : ToString DoorState where
  toString
    | .closed => "closed"
    | .releasing => "releasing"
    | .opened => "open"
    | .closing => "closing"
    | .unknown => "unknown"

inductive DoorInput where
  | cmdOpen
  | cmdClose
  | sensorClosed
  | sensorOpen
  | timeout
  deriving DecidableEq, Repr

namespace DoorState

-- The door table of docs/cargo-bay-model.md.
-- Pairs that are not listed keep the state.
def step : DoorState → DoorInput → DoorState
  | .closed,    .cmdOpen      => .releasing
  | .closed,    .sensorOpen   => .unknown
  | .releasing, .sensorOpen   => .opened
  | .releasing, .timeout      => .unknown
  | .opened,    .cmdClose     => .closing
  | .opened,    .sensorClosed => .closed
  | .closing,   .cmdOpen      => .releasing
  | .closing,   .sensorClosed => .closed
  | .closing,   .timeout      => .unknown
  | .unknown,   .cmdOpen      => .releasing
  | .unknown,   .cmdClose     => .closing
  | .unknown,   .sensorClosed => .closed
  | .unknown,   .sensorOpen   => .opened
  | state,      _             => state

def lockOn : DoorState → Bool
  | .releasing => true
  | _ => false

def motorOn : DoorState → Bool
  | .closing => true
  | _ => false

end DoorState

inductive Debounced where
  | unknown
  | closed
  | opened
  deriving DecidableEq, Repr

-- A shut door is not reported as closed
-- while the lock is settling:
-- its bolt may still be pulled in.
def debounce (settling shut : Bool) : Debounced :=
  if !shut then .opened
  else if settling then .unknown
  else .closed

end Bay
