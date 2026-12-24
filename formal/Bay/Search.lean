import Std.Data.HashSet
import Bay.Props

namespace Bay

/-- The search is exhaustive within these limits. The total number of commands is not limited. -/
structure Limits where
  /-- Commands on the bus at one time that a node would still accept. -/
  pending : Nat
  /-- Resets of nodes and CC in one run. -/
  resets : Nat
  /-- Steps away from a starting state. Without it the search runs until no new state is left. -/
  depth : Option Nat := none

structure Config where
  state : State
  resets : Nat
  deriving DecidableEq, Hashable

namespace State

def wouldAccept (state : State) (command : Command) : Bool :=
  match command.dest.node with
  | .pixhawk => accepts ⟨.pixhawk, state.pixhawk.trip⟩ state.pixhawk.last command
  | id => (state.doorNode? id).any fun node => accepts ⟨id, node.trip⟩ node.last command

/-- Removes the messages that can never matter again and the details that CC never reads.
A refused command stays refused, because trip counters and accepted numbers only grow.
A status that does not echo the last number sent to its node will never be trusted, because every
later number of CC is new. Such a status is kept only while it can teach CC a newer address,
and then without its content. Of a trusted status CC reads only the belief it gives. -/
private def prune (state : State) : State :=
  let blank (id : NodeId) : Report :=
    match id with
    | .pixhawk => .drive false false
    | _ => .door .unknown
  { state with
    commands := state.commands.filter state.wouldAccept
    statuses := state.statuses.foldl (init := []) fun kept status =>
      match state.cc.link? status.sender.node with
      | none => kept
      | some link =>
        if status.echo.isSome && status.echo == link.sent then
          let report :=
            if status.report.belief == .nothing then blank status.sender.node else status.report
          insertSorted { status with report } kept
        else if link.trip.any (fun known => status.sender.trip ≤ known) then
          kept
        else
          insertSorted { status with echo := none, report := blank status.sender.node } kept }

private def numbersOf (state : State) (id : NodeId) : List Number :=
  let last := match id with
    | .pixhawk => state.pixhawk.last
    | id => (state.doorNode? id).bind (·.last)
  let all := ((state.cc.link? id).bind (·.sent)).toList ++ last.toList
    ++ (state.commands.filter (·.dest.node == id)).map (·.number)
    ++ (state.statuses.filter (·.sender.node == id)).filterMap (·.echo)
  all.foldl (init := []) fun sorted number => insertSorted number sorted

/-- Makes equal situations equal states. Numbers are only compared within one node, so for each
node the numbers in use are replaced by 1, 2, 3 in the same order. CC then counts from zero in a
later trip, which keeps its next number greater than all of them: this is what its stored trip
counter guarantees. -/
def canonical (state : State) : State :=
  let state := state.prune
  let inUse := state.nodeIds.map fun id => (id, state.numbersOf id)
  let rank (id : NodeId) (number : Number) : Number :=
    match inUse.lookup id with
    | some numbers => { trip := 0, counter := numbers.findIdx (· == number) + 1 }
    | none => number
  let relink (id : NodeId) (link : Link) : Link := { link with sent := link.sent.map (rank id) }
  { state with
    cc := { trip := 1, counter := 0, hatch := relink .hatch state.cc.hatch,
            lockers := state.cc.lockers.zipIdx.map fun (link, slot) => relink (.locker slot) link,
            pixhawk := relink .pixhawk state.cc.pixhawk }
    hatch := { state.hatch with last := state.hatch.last.map (rank .hatch) }
    lockers := state.lockers.zipIdx.map fun (node, slot) =>
      { node with last := node.last.map (rank (.locker slot)) }
    pixhawk := { state.pixhawk with last := state.pixhawk.last.map (rank .pixhawk) }
    commands := state.commands.map fun command =>
      { command with number := rank command.dest.node command.number }
    statuses := state.statuses.map fun status =>
      { status with echo := status.echo.map (rank status.sender.node) } }

end State

def Config.successors (config : Config) (limits : Limits) : List (Step × Config) :=
  config.state.successors.filterMap fun (step, state) =>
    if state == config.state then none else
    let resets :=
      match step with
      | .nodeResets _ | .ccResets => config.resets + 1
      | _ => config.resets
    let next : Config := { state := state.canonical, resets }
    if next.state.commands.length ≤ limits.pending && resets ≤ limits.resets then some (step, next) else none

inductive Outcome where
  | safe (states : Nat)
  /-- `origin` is the index of the starting state that the trace begins in. -/
  | violation (property : String) (origin : Nat) (trace : List Step)

/-- Breadth-first search from all starting states at once, over every order of steps within the limits.
The first violation found has a shortest trace. -/
def search (starts : List State) (limits : Limits) : Outcome := Id.run do
  let mut seen : Std.HashSet Config := {}
  let mut frontier : Array (Config × Nat × List Step) := #[]
  for (start, origin) in starts.zipIdx do
    let config : Config := { state := start.canonical, resets := 0 }
    if let some property := config.state.violated then
      return .violation property origin []
    if !seen.contains config then
      seen := seen.insert config
      frontier := frontier.push (config, origin, [])
  let mut depth := 0
  while !frontier.isEmpty && limits.depth.all (depth < ·) do
    depth := depth + 1
    let mut next : Array (Config × Nat × List Step) := #[]
    for (config, origin, path) in frontier do
      for (step, reached) in config.successors limits do
        if seen.contains reached then
          continue
        seen := seen.insert reached
        if let some property := reached.state.violated then
          return .violation property origin (step :: path).reverse
        next := next.push (reached, origin, step :: path)
    frontier := next
  return .safe seen.size

inductive Move where
  | step (taken : Step)
  /-- CC receives the current status of the node. -/
  | hears (id : NodeId)
  /-- The node receives the last command that CC sent to it. -/
  | delivers (id : NodeId)

def Move.toStep (state : State) : Move → Option Step
  | .step taken => some taken
  | .hears id => (state.statusOf id).map .ccReceives
  | .delivers id => do
    let link ← state.cc.link? id
    let number ← link.sent
    let command ← state.commands.find? fun command => command.dest.node == id && command.number == number
    some (.nodeReceives command)

/-- One delivery with two lockers: open the hatch, open locker 0, close both, drive. -/
def delivery : List Move :=
  let closes (id : NodeId) : List Move :=
    [.step (.doorShuts id), .step (.boltReturns id), .step (.lockSettled id), .step (.nodeScans id), .hears id]
  [.hears .pixhawk, .hears .hatch, .hears (.locker 0), .hears (.locker 1),
   .step (.ccSends .pixhawk .confirm), .delivers .pixhawk, .hears .pixhawk,
   .step (.ccSends .hatch .openDoor), .delivers .hatch,
   .step (.doorOpens .hatch), .step (.nodeScans .hatch), .hears .hatch,
   .step (.ccSends (.locker 0) .openDoor), .delivers (.locker 0),
   .step (.doorOpens (.locker 0)), .step (.nodeScans (.locker 0)), .hears (.locker 0),
   .step (.ccSends (.locker 0) .closeDoor), .delivers (.locker 0)]
  ++ closes (.locker 0) ++
  [.step (.lockSettled (.locker 1)), .step (.nodeScans (.locker 1)),
   .step (.ccSends (.locker 1) .confirm), .delivers (.locker 1), .hears (.locker 1),
   .step (.ccSends .hatch .closeDoor), .delivers .hatch]
  ++ closes .hatch ++
  [.step (.ccSends .pixhawk .allowDrive), .delivers .pixhawk, .step .roverStarts]

/-- Runs the delivery and returns its steps and every state on the way, the first one included.
It fails if a move is not possible, a property is violated, locker 0 never opens,
or the rover does not end up moving with every door latched. -/
def runDelivery : Except String (List Step × List State) := do
  let mut state := State.start 2
  let mut states : Array State := #[state]
  let mut steps : Array Step := #[]
  let mut lockerWasOpen := false
  for move in delivery do
    let some step := move.toStep state
      | throw s!"after {steps.size} steps: nothing to deliver"
    let some next := state.apply step
      | throw s!"after {steps.size} steps: not possible: {step}"
    if let some property := next.violated then
      throw s!"after {steps.size} steps: {property} is violated by: {step}"
    state := next
    states := states.push state
    steps := steps.push step
    lockerWasOpen := lockerWasOpen || !state.latched (.locker 0)
  if !lockerWasOpen then
    throw "locker 0 never opened"
  if !(state.world.moving && state.doorIds.all state.latched) then
    throw "the rover does not move with every door latched at the end"
  return (steps.toList, states.toList)

end Bay
