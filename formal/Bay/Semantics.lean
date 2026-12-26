import Bay.System

namespace Bay

open State

/-- The small-step semantics as inference rules.
`Trans state step next` reads:
`step` can happen in `state` and leads to `next`.
The premises of a rule are the conditions of the step.
Every rule ends with `sync`.
A received command has two rules:
one for a door node and one for the Pixhawk.
A reset has a rule for each of the door node,
the Pixhawk and CC,
and a second rule for each of them
that halts it at the maximum trip. -/
inductive Trans : State → Step → State → Prop where
  | ccSends
    {state : State} {id : NodeId} {action : Action}
    {cc : CC} {command : Command} :
    state.cc.send id action = some (cc, command) →
    Trans state (.ccSends id action)
      (sync
        { state with
          cc
          commands := insertSorted command state.commands })
  | ccReceives
    {state : State} {status : Status} :
    status ∈ state.statuses →
    state.cc.halted = false →
    Trans state (.ccReceives status)
      (sync { state with cc := state.cc.receive status })
  | driveReceives
    {state : State} {command : Command}
    {next : DriveNode} :
    command ∈ state.commands →
    command.dest.node = .pixhawk →
    state.pixhawk.halted = false →
    state.pixhawk.receive command = some next →
    Trans state (.nodeReceives command)
      (sync { state with pixhawk := next })
  | doorReceives
    {state : State} {command : Command}
    {node next : DoorNode} :
    command ∈ state.commands →
    state.doorNode? command.dest.node = some node →
    node.halted = false →
    node.receive command.dest.node command = some next →
    Trans state (.nodeReceives command)
      (sync (state.setDoorNode command.dest.node next))
  | nodeScans
    {state : State} {id : NodeId}
    {node : DoorNode} {body : DoorBody} :
    state.doorNode? id = some node →
    node.halted = false →
    state.world.door? id = some body →
    Trans state (.nodeScans id)
      (sync (state.setDoorNode id (node.scan body.shut)))
  | timeout
    {state : State} {id : NodeId} {node : DoorNode} :
    state.doorNode? id = some node →
    node.halted = false →
    node.door.lockOn = true ∨ node.door.motorOn = true →
    Trans state (.timeout id)
      (sync (state.setDoorNode id node.timeout))
  | lockSettled
    {state : State} {id : NodeId}
    {node : DoorNode} {body : DoorBody} :
    state.doorNode? id = some node →
    node.halted = false →
    state.world.door? id = some body →
    node.settling = true →
    body.boltFree = false →
    Trans state (.lockSettled id)
      (sync (state.setDoorNode id node.settled))
  | boltReturns
    {state : State} {id : NodeId}
    {node : DoorNode} {body : DoorBody} :
    state.doorNode? id = some node →
    state.world.door? id = some body →
    body.boltFree = true →
    node.door.lockOn = false →
    Trans state (.boltReturns id)
      (sync
        { state with
          world :=
            state.world.setDoor id
              { body with boltFree := false } })
  | doorOpens
    {state : State} {id : NodeId} {body : DoorBody} :
    state.world.door? id = some body →
    body.shut = true →
    body.boltFree = true →
    Trans state (.doorOpens id)
      (sync
        { state with
          world :=
            state.world.setDoor id
              { body with shut := false } })
  | doorShuts
    {state : State} {id : NodeId} {body : DoorBody} :
    state.world.door? id = some body →
    body.shut = false →
    Trans state (.doorShuts id)
      (sync
        { state with
          world :=
            state.world.setDoor id
              { body with shut := true } })
  | roverStarts
    {state : State} :
    state.pixhawk.permit = true →
    state.world.moving = false →
    Trans state .roverStarts
      (sync
        { state with
          world := { state.world with moving := true } })
  | roverStops
    {state : State} :
    state.world.moving = true →
    Trans state .roverStops
      (sync
        { state with
          world := { state.world with moving := false } })
  | driveResets
    {state : State} :
    state.pixhawk.trip < maxCount →
    Trans state (.nodeResets .pixhawk)
      (sync { state with pixhawk := state.pixhawk.reset })
  | driveHalts
    {state : State} :
    state.pixhawk.trip = maxCount →
    Trans state (.nodeResets .pixhawk)
      (sync { state with pixhawk := state.pixhawk.halt })
  | doorResets
    {state : State} {id : NodeId} {node : DoorNode} :
    state.doorNode? id = some node →
    node.trip < maxCount →
    Trans state (.nodeResets id)
      (sync (state.setDoorNode id node.reset))
  | doorHalts
    {state : State} {id : NodeId} {node : DoorNode} :
    state.doorNode? id = some node →
    node.trip = maxCount →
    Trans state (.nodeResets id)
      (sync (state.setDoorNode id node.halt))
  | ccResets
    {state : State} :
    state.cc.trip < maxCount →
    Trans state .ccResets
      (sync { state with cc := state.cc.reset })
  | ccHalts
    {state : State} :
    state.cc.trip = maxCount →
    Trans state .ccResets
      (sync { state with cc := state.cc.halt })

/-- Every state the system can get into,
with any number of lockers. -/
inductive Reachable (lockers : Nat) : State → Prop where
  | start : Reachable lockers (State.start lockers)
  | step
    {state next : State} {step : Step} :
    Reachable lockers state →
    Trans state step next →
    Reachable lockers next

/-- A `guard` followed by more work is an `if`.
It lets `simp` read the conditions of `apply`
in the proof of `trans_iff_apply`. -/
private theorem guard_bind {α : Type}
    {cond : Prop} [Decidable cond]
    (rest : Unit → Option α) :
    (guard cond : Option Unit).bind rest
      = if cond then rest () else none := by
  unfold guard
  split <;> rfl

/-- The rules allow exactly the steps
that the function `apply` allows.
So the proofs about `Trans`
and the search, which runs `apply`,
speak about the same system. -/
theorem trans_iff_apply
    {state next : State} {step : Step} :
    Trans state step next
      ↔ state.apply step = some next := by
  constructor
  · intro trans
    cases trans with
    | doorReceives mem found accepted =>
      rename_i command node next
      simp only [State.apply]
      split
      · simp_all [State.doorNode?]
      · simp_all [guard_bind]
    | doorResets found small =>
      rename_i id node
      cases id <;>
        simp_all [State.apply, State.doorNode?]
    | doorHalts found full =>
      rename_i id node
      cases id <;>
        simp_all [State.apply, State.doorNode?]
    | _ => simp_all [State.apply, guard_bind]
  · intro eq
    cases step <;>
      simp
        [ State.apply
        , guard_bind
        , Option.bind_eq_some_iff
        ] at eq
    case ccSends =>
      obtain ⟨cc, command, sent, rfl⟩ := eq
      exact .ccSends sent
    case ccReceives =>
      obtain ⟨_, ⟨mem, live, rfl⟩, rfl⟩ := eq
      exact .ccReceives mem live
    case nodeReceives =>
      obtain ⟨moved, ⟨mem, eq⟩, rfl⟩ := eq
      split at eq
      · rename_i dest
        simp [Option.bind_eq_some_iff] at eq
        obtain ⟨live, node, accepted, rfl⟩ := eq
        exact .driveReceives mem dest live accepted
      · simp [Option.bind_eq_some_iff] at eq
        obtain
          ⟨node, found, live, next, accepted, rfl⟩ := eq
        exact .doorReceives mem found live accepted
    case nodeScans =>
      obtain
        ⟨node, found, _, ⟨live, body, there, rfl⟩, rfl⟩ :=
        eq
      exact .nodeScans found live there
    case timeout =>
      obtain
        ⟨node, found, _, ⟨live, on, rfl⟩, rfl⟩ := eq
      exact .timeout found live on
    case lockSettled =>
      obtain
        ⟨ node, found, body, there, _
        , ⟨live, guard, rfl⟩, rfl ⟩ := eq
      exact .lockSettled found live there guard.1 guard.2
    case boltReturns =>
      obtain ⟨node, found, body, there, guard, rfl⟩ := eq
      exact .boltReturns found there guard.1 guard.2
    case doorOpens =>
      obtain ⟨body, there, ⟨shut, bolt⟩, rfl⟩ := eq
      exact .doorOpens there shut bolt
    case doorShuts =>
      obtain ⟨body, there, shut, rfl⟩ := eq
      exact .doorShuts there shut
    case roverStarts =>
      obtain ⟨⟨permit, standing⟩, rfl⟩ := eq
      exact .roverStarts permit standing
    case roverStops =>
      obtain ⟨moving, rfl⟩ := eq
      exact .roverStops moving
    case nodeResets id =>
      obtain ⟨moved, eq, rfl⟩ := eq
      cases id with
      | pixhawk =>
        by_cases small : state.pixhawk.trip < maxCount
        · simp [small] at eq
          subst eq
          exact .driveResets small
        · simp [small] at eq
          subst eq
          exact .driveHalts (eq_maxCount_of_not_lt small)
      | _ =>
        simp [Option.bind_eq_some_iff] at eq
        obtain ⟨node, found, eq⟩ := eq
        by_cases small : node.trip < maxCount
        · simp [small] at eq
          subst eq
          exact .doorResets found small
        · simp [small] at eq
          subst eq
          exact
            .doorHalts found (eq_maxCount_of_not_lt small)
    case ccResets =>
      obtain ⟨moved, eq, rfl⟩ := eq
      by_cases small : state.cc.trip < maxCount
      · simp [small] at eq
        subst eq
        exact .ccResets small
      · simp [small] at eq
        subst eq
        exact .ccHalts (eq_maxCount_of_not_lt small)

end Bay
