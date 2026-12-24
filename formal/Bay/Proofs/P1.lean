import Bay.Proofs.Local

-- P1 for every reachable state,
-- with any number of lockers.
-- The invariant holds at the start,
-- every rule of `Trans` keeps it,
-- and it implies P1.

namespace Bay

open State

/-- The invariant of one door,
taken from the invariant of the system.
The proofs below use it to call the `good_` lemmas. -/
theorem Inv.at
    {lockers : Nat} {state : State} {id : NodeId}
    {node : DoorNode} {body : DoorBody} {link : Link}
    (inv : Inv lockers state)
    (found : state.doorNode? id = some node)
    (there : state.world.door? id = some body)
    (known : state.cc.link? id = some link) :
    View.Good
      { id, node, body, link
      , ccTrip := state.cc.trip
      , counter := state.cc.counter
      , commands := state.commands
      , statuses := state.statuses } :=
  inv.good id _
    (by
      simp
        [ State.view?
        , found
        , there
        , known
        ])

/-- A step that changes the node of one door
keeps the invariant if that door stays good.
The other doors need no proof. -/
theorem inv_setDoorNode
    {lockers : Nat} {state : State} {id : NodeId}
    {node next : DoorNode}
    (inv : Inv lockers state)
    (found : state.doorNode? id = some node)
    (good : ∀ body link,
      state.world.door? id = some body →
      state.cc.link? id = some link →
      View.Good
        { id, node := next, body, link
        , ccTrip := state.cc.trip
        , counter := state.cc.counter
        , commands := state.commands
        , statuses := state.statuses }) :
    Inv lockers (state.setDoorNode id next) := by
  refine
    ⟨ by simpa using inv.bodies
    , by simpa using inv.nodes
    , by simpa using inv.links
    , ?_ ⟩
  intro other view eq
  obtain
    ⟨node', body, link, found', there, known, rfl⟩ :=
    view?_parts eq
  simp only
    [ setDoorNode_world
    , setDoorNode_cc
    , setDoorNode_commands
    , setDoorNode_statuses
    ] at there known ⊢
  by_cases same : other = id
  · subst same
    rw [doorNode?_setDoorNode_self found] at found'
    cases found'
    exact good body link there known
  · rw [doorNode?_setDoorNode_ne same] at found'
    exact inv.at found' there known

/-- A step that changes the body of one door
keeps the invariant if that door stays good.
The other doors need no proof. -/
theorem inv_setDoor
    {lockers : Nat} {state : State} {id : NodeId}
    {body next : DoorBody}
    (inv : Inv lockers state)
    (there : state.world.door? id = some body)
    (good : ∀ node link,
      state.doorNode? id = some node →
      state.cc.link? id = some link →
      View.Good
        { id, node, body := next, link
        , ccTrip := state.cc.trip
        , counter := state.cc.counter
        , commands := state.commands
        , statuses := state.statuses }) :
    Inv lockers
      { state with
        world := state.world.setDoor id next } := by
  refine
    ⟨ by simpa using inv.bodies
    , inv.nodes
    , inv.links
    , ?_ ⟩
  intro other view eq
  obtain
    ⟨node, body', link, found, there', known, rfl⟩ :=
    view?_parts eq
  by_cases same : other = id
  · subst same
    rw [World.door?_setDoor_self there] at there'
    cases there'
    exact good node link found known
  · rw [World.door?_setDoor_ne same] at there'
    exact inv.at found there' known

/-- CC sends a command.
The addressed door is covered by `good_sendHere`,
the others by `good_sendElsewhere`. -/
theorem inv_ccSends
    {lockers : Nat} {state : State} {id : NodeId}
    {action : Action} {cc : CC} {command : Command}
    (inv : Inv lockers state)
    (sent : state.cc.send id action = some (cc, command)) :
    Inv lockers
      { state with
        cc
        commands :=
          insertSorted command state.commands } := by
  obtain ⟨small, link, trip, known, tripKnown, rfl, rfl⟩ :=
    CC.send_spec sent
  refine
    ⟨ inv.bodies
    , inv.nodes
    , by simpa using inv.links
    , ?_ ⟩
  intro other view eq
  obtain
    ⟨node, body, link', found, there, known', rfl⟩ :=
    view?_parts eq
  dsimp only at found there known' ⊢
  simp only [CC.setLink_trip, CC.setLink_counter]
  by_cases same : other = id
  · subst same
    rw [CC.link?_setLink_self
      (cc :=
        { state.cc with
          counter := state.cc.counter + 1 })
      known] at known'
    cases known'
    exact
      View.good_sendHere (inv.at found there known)
        small tripKnown (fun _ mem => mem_insertSorted mem)
  · rw [CC.link?_setLink_ne same] at known'
    refine
      View.good_sendElsewhere (inv.at found there known')
        small (fun _ mem => ?_)
    rcases mem_insertSorted mem with rfl | old
    · exact .inl (fun eq => same eq.symm)
    · exact .inr old

/-- CC receives a status.
Only the link of the sender changes.
A status of an unknown node changes nothing. -/
theorem inv_ccReceives
    {lockers : Nat} {state : State} {status : Status}
    (inv : Inv lockers state)
    (mem : status ∈ state.statuses) :
    Inv lockers
      { state with cc := state.cc.receive status } := by
  cases known : state.cc.link? status.sender.node with
  | none =>
    have same : state.cc.receive status = state.cc := by
      unfold CC.receive
      rw [known]
    rw [same]
    exact inv
  | some link =>
    rw [CC.receive_eq known]
    refine
      ⟨ inv.bodies
      , inv.nodes
      , by simpa using inv.links
      , ?_ ⟩
    intro other view eq
    obtain
      ⟨node, body, link', found, there, known', rfl⟩ :=
      view?_parts eq
    dsimp only at found there known' ⊢
    simp only [CC.setLink_trip, CC.setLink_counter]
    by_cases same : other = status.sender.node
    · subst same
      rw [CC.link?_setLink_self known] at known'
      cases known'
      exact
        View.good_hears (inv.at found there known) mem rfl
    · rw [CC.link?_setLink_ne same] at known'
      exact inv.at found there known'

/-- CC resets.
The links of all doors become blank at once,
so every door needs `good_ccResets`. -/
theorem inv_ccResets
    {lockers : Nat} {state : State}
    (inv : Inv lockers state)
    (small : state.cc.trip < maxCount) :
    Inv lockers { state with cc := state.cc.reset } := by
  refine
    ⟨ inv.bodies
    , inv.nodes
    , by simpa [CC.reset, CC.start] using inv.links
    , ?_ ⟩
  intro id view eq
  obtain
    ⟨node, body, link', found, there, known', rfl⟩ :=
    view?_parts eq
  have blank :
      link' = .blank
        ∧ ∃ link, state.cc.link? id = some link := by
    cases id with
    | hatch =>
      simp [CC.link?, CC.reset, CC.start] at known' ⊢
      exact known'.symm
    | locker slot =>
      simp
        [ CC.link?
        , CC.reset
        , CC.start
        , List.getElem?_replicate
        ] at known' ⊢
      exact
        ⟨ known'.2.symm
        , _, List.getElem?_eq_getElem known'.1 ⟩
    | pixhawk => simp [State.doorNode?] at found
  obtain ⟨rfl, link, known⟩ := blank
  exact
    View.good_ccResets (inv.at found there known) small

/-- CC halts.
It keeps what it remembers and only stops,
so every view stays as it was. -/
theorem inv_ccHalts
    {lockers : Nat} {state : State}
    (inv : Inv lockers state) :
    Inv lockers { state with cc := state.cc.halt } := by
  refine
    ⟨ inv.bodies
    , inv.nodes
    , by simpa [CC.halt] using inv.links
    , ?_ ⟩
  intro id view eq
  have same :
      ({ state with cc := state.cc.halt } : State).view? id
        = state.view? id := by
    cases id <;>
      simp [State.view?, State.doorNode?, CC.halt, CC.link?]
  rw [same] at eq
  exact inv.good id view eq

/-- `sync` keeps the invariant.
Every rule ends with `sync`,
so every case of `inv_trans` uses it. -/
theorem inv_sync
    {lockers : Nat} {state : State}
    (inv : Inv lockers state) :
    Inv lockers (sync state) := by
  obtain ⟨length, pulled⟩ := sync_world state
  refine
    ⟨ by rw [length]; exact inv.bodies
    , inv.nodes
    , inv.links
    , ?_ ⟩
  intro id view eq
  obtain ⟨node, body, link, found, there, known, rfl⟩ :=
    view?_parts eq
  simp only [sync_doorNode?, sync_cc, sync_commands]
    at found known ⊢
  obtain ⟨old, origin, change⟩ := pulled id body there
  refine
    View.good_sync (inv.at found origin known) ?_ ?_
  · rcases change with eq | ⟨free, other, again, on⟩
    · exact .inl eq
    · rw [found] at again
      cases again
      exact .inr ⟨free, on⟩
  · intro status mem
    rcases sync_statuses state status mem with
      old | current
    · exact .inl old
    · right
      intro here
      have here : status.sender.node = id := here
      rw [here] at current
      exact current node found

/-- The invariant holds at the start.
The base case of `inv_reachable`. -/
theorem inv_start (lockers : Nat) :
    Inv lockers (State.start lockers) := by
  show Inv lockers (sync _)
  apply inv_sync
  refine
    ⟨ by simp [World.start]
    , by simp
    , by simp [CC.start]
    , ?_ ⟩
  intro id view eq
  obtain ⟨node, body, link, found, there, known, rfl⟩ :=
    view?_parts eq
  cases id with
  | hatch =>
    simp
      [ doorNode?
      , World.door?
      , World.start
      , CC.link?
      , CC.start
      ] at found there known
    subst found there known
    exact View.good_start .hatch
  | locker slot =>
    simp
      [ doorNode?
      , World.door?
      , World.start
      , CC.link?
      , CC.start
      , List.getElem?_replicate
      ] at found there known
    obtain ⟨_, rfl⟩ := found
    obtain ⟨_, rfl⟩ := there
    obtain ⟨_, rfl⟩ := known
    exact View.good_start (.locker slot)
  | pixhawk => simp [doorNode?] at found

/-- Every rule keeps the invariant.
The step case of `inv_reachable`,
with one case for each rule of `Trans`. -/
theorem inv_trans
    {lockers : Nat} {state next : State} {step : Step}
    (inv : Inv lockers state)
    (trans : Trans state step next) :
    Inv lockers next := by
  cases trans with
  | ccSends sent => exact inv_sync (inv_ccSends inv sent)
  | ccReceives mem _ =>
    exact inv_sync (inv_ccReceives inv mem)
  | ccHalts _ => exact inv_sync (inv_ccHalts inv)
  -- These four steps touch no door and no message.
  | driveReceives
  | roverStarts
  | roverStops
  | driveResets _
  | driveHalts _ =>
    refine inv_sync ⟨inv.bodies, inv.nodes, inv.links, ?_⟩
    exact inv.good
  | doorReceives mem found live accepted =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there known
    exact
      View.good_receive (inv.at found there known)
        mem live accepted
  | nodeScans found _ there =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there' known
    obtain rfl := Option.some.inj (there.symm.trans there')
    exact View.good_scan (inv.at found there known)
  | timeout found =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there known
    exact View.good_timeout (inv.at found there known)
  | lockSettled found _ there _ returned =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there' known
    obtain rfl := Option.some.inj (there.symm.trans there')
    exact
      View.good_settled (inv.at found there known) returned
  | boltReturns _ there =>
    refine inv_sync (inv_setDoor inv there ?_)
    intro node link found known
    exact View.good_boltReturns (inv.at found there known)
  | doorOpens there _ free =>
    refine inv_sync (inv_setDoor inv there ?_)
    intro node link found known
    exact
      View.good_doorOpens (inv.at found there known) free
  | doorShuts there isOpen =>
    refine inv_sync (inv_setDoor inv there ?_)
    intro node link found known
    exact
      View.good_doorShuts (inv.at found there known) isOpen
  | doorResets found small =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there known
    exact View.good_reset (inv.at found there known) small
  | ccResets small =>
    exact inv_sync (inv_ccResets inv small)
  | doorHalts found _ =>
    refine inv_sync (inv_setDoorNode inv found ?_)
    intro body link there known
    exact View.good_halt (inv.at found there known)

/-- The invariant holds in every reachable state.
Induction over the run:
`inv_start` is the base, `inv_trans` is the step. -/
theorem inv_reachable
    {lockers : Nat} {state : State}
    (reachable : Reachable lockers state) :
    Inv lockers state := by
  induction reachable with
  | start => exact inv_start lockers
  | step _ trans inv => exact inv_trans inv trans

/-- The invariant implies P1.
It turns the statement about views
into the check `State.p1` that the search also runs. -/
theorem p1_of_inv
    {lockers : Nat} {state : State}
    (inv : Inv lockers state) :
    state.p1 = true := by
  unfold State.p1
  rw [List.all_eq_true]
  intro id mem
  have parts :
      ∃ node body link,
        state.doorNode? id = some node
          ∧ state.world.door? id = some body
          ∧ state.cc.link? id = some link := by
    simp [State.doorIds] at mem
    have bodies := inv.bodies
    have nodes := inv.nodes
    have links := inv.links
    rcases mem with rfl | ⟨slot, inside, rfl⟩
    · exact ⟨_, _, _, rfl, rfl, rfl⟩
    · refine
        ⟨ state.lockers[slot]
        , state.world.lockers[slot]'(by omega)
        , state.cc.lockers[slot]'(by omega)
        , ?_, ?_, ?_ ⟩ <;>
        simp [doorNode?, World.door?, CC.link?]
  obtain ⟨node, body, link, found, there, known⟩ :=
    parts
  have good := inv.at found there known
  simp only
    [ State.latched
    , State.lockOn
    , CC.believes
    , found
    , there
    , known
    , Option.any_some
    ]
  cases believed : link.belief == .closed
  · rfl
  · obtain ⟨latched, off, _⟩ :=
      good.safe (.inl (by simpa using believed))
    have latched : body.latched = true := latched
    have off : node.door.lockOn = false := off
    simp [latched, off]

/-- P1 holds in every reachable state:
if CC trusts that a door is closed,
the door is latched and its lock coil is off.
This is the main result,
for any number of lockers and a run of any length. -/
theorem p1_holds
    {lockers : Nat} {state : State}
    (reachable : Reachable lockers state) :
    state.p1 = true :=
  p1_of_inv (inv_reachable reachable)

end Bay
