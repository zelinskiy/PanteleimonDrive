import Bay.Node
import Bay.World
import Bay.CC

namespace Bay

def insertSorted [Ord α] (item : α) : List α → List α
  | [] => [item]
  | head :: rest =>
    match compare item head with
    | .lt => item :: head :: rest
    | .eq => head :: rest
    | .gt => head :: insertSorted item rest

structure State where
  world : World
  hatch : DoorNode
  lockers : List DoorNode
  pixhawk : DriveNode
  cc : CC
  /-- The bus keeps every message ever sent.
  Both lists are sorted and have no duplicates. -/
  commands : List Command
  statuses : List Status
  deriving DecidableEq, Hashable, Repr

inductive Step where
  | ccSends (id : NodeId) (action : Action)
  | ccReceives (status : Status)
  | nodeReceives (command : Command)
  | nodeScans (id : NodeId)
  | timeout (id : NodeId)
  | lockSettled (id : NodeId)
  | boltReturns (id : NodeId)
  | doorOpens (id : NodeId)
  | doorShuts (id : NodeId)
  | roverStarts
  | roverStops
  | nodeResets (id : NodeId)
  | ccResets
  deriving DecidableEq, Repr

instance : ToString Step where
  toString
    | .ccSends id action => s!"CC sends {action} to {id}"
    | .ccReceives status =>
      let echo := match status.echo with
        | some number => toString number
        | none => "none"
      let report := match status.report with
        | .door state => toString state
        | .drive permit standing =>
          s!"permit {permit}, standing {standing}"
      s!"CC receives a status of {status.sender.node}: "
        ++ s!"{report}, echo {echo}"
    | .nodeReceives command =>
      s!"{command.dest.node} receives "
        ++ s!"{command.action} {command.number}"
    | .nodeScans id => s!"{id} reads its sensor"
    | .timeout id => s!"{id} times out"
    | .lockSettled id => s!"{id} ends its settle time"
    | .boltReturns id => s!"the lock bolt of {id} returns"
    | .doorOpens id => s!"the door of {id} opens"
    | .doorShuts id => s!"the door of {id} is shut"
    | .roverStarts => "the rover starts to move"
    | .roverStops => "the rover stops"
    | .nodeResets id => s!"{id} resets"
    | .ccResets => "CC resets"

namespace State

def doorIds (state : State) : List NodeId :=
  .hatch :: (List.range state.lockers.length).map .locker

def nodeIds (state : State) : List NodeId :=
  state.doorIds ++ [.pixhawk]

def doorNode? (state : State) : NodeId → Option DoorNode
  | .hatch => some state.hatch
  | .locker slot => state.lockers[slot]?
  | .pixhawk => none

def setDoorNode (state : State) (id : NodeId)
    (node : DoorNode) : State :=
  match id with
  | .hatch => { state with hatch := node }
  | .locker slot =>
    { state with lockers := state.lockers.set slot node }
  | .pixhawk => state

def statusOf (state : State) : NodeId → Option Status
  | .pixhawk =>
    if state.pixhawk.halted
    then none
    else some (state.pixhawk.status !state.world.moving)
  | id =>
    (state.doorNode? id).bind fun node =>
      if node.halted then none else some (node.status id)

/-- Runs after every step.
A coil that is on pulls its bolt in.
Every node also puts its current status on the bus.
A real node sends fewer statuses,
so the model allows more behaviour than the hardware,
never less:
delivery is not forced. -/
def sync (state : State) : State :=
  let world :=
    state.doorIds.foldl (init := state.world)
      fun world id =>
        match state.doorNode? id, world.door? id with
        | some node, some body =>
          if node.door.lockOn
          then
            world.setDoor id { body with boltFree := true }
          else world
        | _, _ => world
  let state := { state with world }
  let statuses :=
    state.nodeIds.foldl (init := state.statuses)
      fun statuses id =>
        match state.statusOf id with
        | some status => insertSorted status statuses
        | none => statuses
  { state with statuses }

def start (lockers : Nat) : State :=
  sync
    { world := .start lockers
    , hatch := .start
    , lockers := List.replicate lockers .start
    , pixhawk := .start
    , cc := .start lockers
    , commands := []
    , statuses := []
    }

/-- `none` when the step is not possible in this state. -/
def apply (state : State) (step : Step) : Option State :=
  sync <$> match step with
  | .ccSends id action => do
    let (cc, command) ← state.cc.send id action
    let commands := insertSorted command state.commands
    some { state with cc, commands }
  | .ccReceives status => do
    guard (state.statuses.contains status)
    guard (!state.cc.halted)
    some { state with cc := state.cc.receive status }
  | .nodeReceives command => do
    guard (state.commands.contains command)
    match command.dest.node with
    | .pixhawk => do
      guard (!state.pixhawk.halted)
      let node ← state.pixhawk.receive command
      some { state with pixhawk := node }
    | id => do
      let node ← state.doorNode? id
      guard (!node.halted)
      let node ← node.receive id command
      some (state.setDoorNode id node)
  | .nodeScans id => do
    let node ← state.doorNode? id
    guard (!node.halted)
    let body ← state.world.door? id
    some (state.setDoorNode id (node.scan body.shut))
  | .timeout id => do
    let node ← state.doorNode? id
    guard (!node.halted)
    guard (node.door.lockOn || node.door.motorOn)
    some (state.setDoorNode id node.timeout)
  -- Assumption:
  -- the settle time is longer
  -- than the bolt needs to return.
  | .lockSettled id => do
    let node ← state.doorNode? id
    let body ← state.world.door? id
    guard (!node.halted)
    guard (node.settling && !body.boltFree)
    some (state.setDoorNode id node.settled)
  | .boltReturns id => do
    let node ← state.doorNode? id
    let body ← state.world.door? id
    guard (body.boltFree && !node.door.lockOn)
    let body := { body with boltFree := false }
    some { state with world := state.world.setDoor id body }
  -- Assumption:
  -- a shut door opens only while its bolt is pulled in.
  | .doorOpens id => do
    let body ← state.world.door? id
    guard (body.shut && body.boltFree)
    let body := { body with shut := false }
    some { state with world := state.world.setDoor id body }
  | .doorShuts id => do
    let body ← state.world.door? id
    guard !body.shut
    let body := { body with shut := true }
    some { state with world := state.world.setDoor id body }
  -- Assumption:
  -- the rover starts to move only with a drive permit.
  | .roverStarts => do
    guard (state.pixhawk.permit && !state.world.moving)
    let world := { state.world with moving := true }
    some { state with world }
  | .roverStops => do
    guard state.world.moving
    let world := { state.world with moving := false }
    some { state with world }
  | .nodeResets .pixhawk =>
    if state.pixhawk.trip < maxCount
    then some { state with pixhawk := state.pixhawk.reset }
    else some { state with pixhawk := state.pixhawk.halt }
  | .nodeResets id => do
    let node ← state.doorNode? id
    if node.trip < maxCount
    then some (state.setDoorNode id node.reset)
    else some (state.setDoorNode id node.halt)
  | .ccResets =>
    if state.cc.trip < maxCount
    then some { state with cc := state.cc.reset }
    else some { state with cc := state.cc.halt }

def candidates (state : State) : List Step :=
  let actions : List Action :=
    [ .openDoor
    , .closeDoor
    , .allowDrive
    , .revokeDrive
    , .confirm
    ]
  state.nodeIds.flatMap
      (fun id => actions.map (Step.ccSends id))
    ++ state.statuses.map .ccReceives
    ++ state.commands.map .nodeReceives
    ++ state.doorIds.flatMap (fun id =>
      [ .nodeScans id
      , .timeout id
      , .lockSettled id
      , .boltReturns id
      , .doorOpens id
      , .doorShuts id
      ])
    ++ [.roverStarts, .roverStops]
    ++ state.nodeIds.map .nodeResets
    ++ [.ccResets]

def successors (state : State) : List (Step × State) :=
  state.candidates.filterMap fun step =>
    (state.apply step).map (step, ·)

end State

end Bay
