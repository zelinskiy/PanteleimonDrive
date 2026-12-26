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
  trip : UInt32
  deriving DecidableEq, Hashable, Ord, Repr

/-- The largest value of a trip or a counter.
A number is never increased at this value:
the step is not possible. -/
def maxCount : UInt32 := 0xFFFFFFFF

/-- `a < maxCount` as a fact about natural numbers.
Used to feed `omega`, which does not read `UInt32`. -/
theorem lt_maxCount_iff {a : UInt32} :
    a < maxCount ↔ a.toNat < 4294967295 := by
  rw [UInt32.lt_iff_toNat_lt]
  rfl

/-- Adding one below the maximum does not wrap:
the 32-bit sum is the sum of the natural numbers.
Used by every proof that a number grows. -/
theorem toNat_succ {a : UInt32} (small : a < maxCount) :
    (a + 1).toNat = a.toNat + 1 := by
  have := lt_maxCount_iff.mp small
  rw [UInt32.toNat_add]
  simp
  omega

/-- The maximum as a natural number.
Used by `uomega`. -/
theorem maxCount_toNat : maxCount.toNat = 4294967295 := rfl

/-- Not below the maximum means at the maximum.
Used to read the rules that halt a node. -/
theorem eq_maxCount_of_not_lt {a : UInt32}
    (not : ¬ a < maxCount) : a = maxCount := by
  have := UInt32.toNat_lt_size a
  have no : ¬ a.toNat < 4294967295 := by
    rw [← lt_maxCount_iff]
    exact not
  rw [← UInt32.toNat_inj]
  simp only [maxCount_toNat]
  have : UInt32.size = 4294967296 := rfl
  omega

/-- `omega` for goals about `UInt32` comparisons:
moves them to natural numbers first.
It sees a sum only after `toNat_succ`. -/
macro "uomega" : tactic =>
  `(tactic|
    ((try simp only
        [ UInt32.lt_iff_toNat_lt
        , UInt32.le_iff_toNat_le
        , ← UInt32.toNat_inj
        , maxCount_toNat
        , UInt32.toNat_zero
        , UInt32.toNat_one
        ] at *) <;> omega))

/-- A message number, as two 32-bit unsigned integers. -/
structure Number where
  trip : UInt32
  counter : UInt32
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
