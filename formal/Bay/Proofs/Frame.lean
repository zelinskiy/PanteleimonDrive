import Bay.Semantics
import Bay.Invariant

-- What a step leaves untouched.
-- Small facts about lists, `sync` and the setters,
-- used by the proof of every rule.

namespace Bay

/-- Inserting an item adds nothing but that item.
Used to tell a new message on the bus from an old one. -/
theorem mem_insertSorted {α : Type} [Ord α]
    {item other : α} {items : List α}
    (mem : other ∈ insertSorted item items) :
    other = item ∨ other ∈ items := by
  induction items with
  | nil => simpa [insertSorted] using mem
  | cons head rest ih =>
    unfold insertSorted at mem
    split at mem
    · simpa using mem
    · exact .inr mem
    · rcases List.mem_cons.mp mem with eq | tail
      · exact .inr (eq ▸ List.mem_cons_self)
      · rcases ih tail with eq | old
        · exact .inl eq
        · exact .inr (List.mem_cons_of_mem _ old)

/-- What every update keeps, the whole fold keeps.
Used for `sync`, which is written as two folds. -/
theorem foldl_keeps {α β : Type} {motive : β → Prop}
    {update : β → α → β}
    (keeps : ∀ acc item,
      motive acc → motive (update acc item))
    (items : List α) (init : β) (base : motive init) :
    motive (items.foldl update init) := by
  induction items generalizing init with
  | nil => exact base
  | cons head rest ih => exact ih _ (keeps _ _ base)

/-- Reading the place that was just written
gives the new value.
The base of the `_self` lemmas for lockers. -/
theorem getElem?_set_same {α : Type}
    {items : List α} {index : Nat} {old next : α}
    (there : items[index]? = some old) :
    (items.set index next)[index]? = some next := by
  obtain ⟨inside, _⟩ :=
    List.getElem?_eq_some_iff.mp there
  exact List.getElem?_set_self inside

/-- Writing one place does not change the others.
The base of the `_ne` lemmas for lockers. -/
theorem getElem?_set_other {α : Type}
    {items : List α} {index other : Nat} {next : α}
    (ne : ¬other = index) :
    (items.set index next)[other]? = items[other]? :=
  List.getElem?_set_ne (fun eq => ne eq.symm)

namespace World

/-- After `setDoor` the door has the new body.
Used for the door that a step changes. -/
theorem door?_setDoor_self
    {world : World} {id : NodeId} {body next : DoorBody}
    (there : world.door? id = some body) :
    (world.setDoor id next).door? id = some next := by
  cases id <;>
    simp_all [door?, setDoor, getElem?_set_same]

/-- `setDoor` does not touch the other doors.
Their invariant carries over unchanged. -/
theorem door?_setDoor_ne
    {world : World} {id other : NodeId} {next : DoorBody}
    (ne : other ≠ id) :
    (world.setDoor id next).door? other
      = world.door? other := by
  cases id <;> cases other <;>
    simp_all [door?, setDoor, getElem?_set_other]

/-- `setDoor` keeps the number of lockers.
`Inv` asks for it. -/
@[simp] theorem setDoor_length
    {world : World} {id : NodeId} {next : DoorBody} :
    (world.setDoor id next).lockers.length
      = world.lockers.length := by
  cases id <;> simp [setDoor]

end World

namespace CC

/-- After `setLink` CC has the new link of the node.
Used for the node that CC talks to in a step. -/
theorem link?_setLink_self
    {cc : CC} {id : NodeId} {link next : Link}
    (there : cc.link? id = some link) :
    (cc.setLink id next).link? id = some next := by
  cases id <;>
    simp_all [link?, setLink, getElem?_set_same]

/-- `setLink` does not touch the other links.
Their invariant carries over unchanged. -/
theorem link?_setLink_ne
    {cc : CC} {id other : NodeId} {next : Link}
    (ne : other ≠ id) :
    (cc.setLink id next).link? other
      = cc.link? other := by
  cases id <;> cases other <;>
    simp_all [link?, setLink, getElem?_set_other]

/-- `setLink` keeps the trip counter of CC,
which the invariant of every door mentions. -/
@[simp] theorem setLink_trip
    {cc : CC} {id : NodeId} {next : Link} :
    (cc.setLink id next).trip = cc.trip := by
  cases id <;> rfl

/-- `setLink` keeps the command counter of CC,
which the invariant of every door mentions. -/
@[simp] theorem setLink_counter
    {cc : CC} {id : NodeId} {next : Link} :
    (cc.setLink id next).counter = cc.counter := by
  cases id <;> rfl

/-- `setLink` keeps the number of lockers CC knows.
`Inv` asks for it. -/
@[simp] theorem setLink_length
    {cc : CC} {id : NodeId} {next : Link} :
    (cc.setLink id next).lockers.length
      = cc.lockers.length := by
  cases id <;> simp [setLink]

/-- What a successful `send` does, spelled out:
the command it makes and the new state of CC.
The proof of `inv_ccSends` uses it
instead of unfolding `send`. -/
theorem send_spec
    {cc next : CC} {id : NodeId} {action : Action}
    {command : Command}
    (sent : cc.send id action = some (next, command)) :
    cc.counter < maxCount
      ∧ ∃ link trip,
      cc.link? id = some link
        ∧ link.trip = some trip
        ∧ command =
          { dest := ⟨id, trip⟩
          , number := ⟨cc.trip, cc.counter + 1⟩
          , action }
        ∧ next =
          ({ cc with counter := cc.counter + 1 }).setLink id
            { link with
              sent := some ⟨cc.trip, cc.counter + 1⟩
              belief :=
                if action.undermines link.belief
                then .nothing
                else link.belief } := by
  simp [send, Option.bind_eq_some_iff] at sent
  obtain
    ⟨link, there, trip, known, _, ⟨_, room⟩, rfl, rfl⟩
    := sent
  have small : cc.counter < maxCount := by
    by_cases yes : cc.counter < maxCount
    · exact yes
    · simp [guard, yes] at room
  exact ⟨small, link, trip, there, known, rfl, rfl⟩

end CC

namespace State

/-- After `setDoorNode` the door has the new node.
Used for the door that a step changes. -/
theorem doorNode?_setDoorNode_self
    {state : State} {id : NodeId} {node next : DoorNode}
    (found : state.doorNode? id = some node) :
    (state.setDoorNode id next).doorNode? id
      = some next := by
  cases id <;>
    simp_all [doorNode?, setDoorNode, getElem?_set_same]

/-- `setDoorNode` does not touch the other nodes.
Their invariant carries over unchanged. -/
theorem doorNode?_setDoorNode_ne
    {state : State} {id other : NodeId} {next : DoorNode}
    (ne : other ≠ id) :
    (state.setDoorNode id next).doorNode? other
      = state.doorNode? other := by
  cases id <;> cases other <;>
    simp_all [doorNode?, setDoorNode, getElem?_set_other]

/-- `setDoorNode` changes a node, not the world.
One of the facts that let `inv_setDoorNode`
look at the node alone. -/
@[simp] theorem setDoorNode_world
    {state : State} {id : NodeId} {next : DoorNode} :
    (state.setDoorNode id next).world = state.world := by
  cases id <;> rfl

/-- `setDoorNode` does not change CC.
Used in `inv_setDoorNode`. -/
@[simp] theorem setDoorNode_cc
    {state : State} {id : NodeId} {next : DoorNode} :
    (state.setDoorNode id next).cc = state.cc := by
  cases id <;> rfl

/-- `setDoorNode` puts no command on the bus.
Used in `inv_setDoorNode`. -/
@[simp] theorem setDoorNode_commands
    {state : State} {id : NodeId} {next : DoorNode} :
    (state.setDoorNode id next).commands
      = state.commands := by
  cases id <;> rfl

/-- `setDoorNode` puts no status on the bus:
only `sync` does.
Used in `inv_setDoorNode`. -/
@[simp] theorem setDoorNode_statuses
    {state : State} {id : NodeId} {next : DoorNode} :
    (state.setDoorNode id next).statuses
      = state.statuses := by
  cases id <;> rfl

/-- `setDoorNode` keeps the number of lockers.
`Inv` asks for it. -/
@[simp] theorem setDoorNode_length
    {state : State} {id : NodeId} {next : DoorNode} :
    (state.setDoorNode id next).lockers.length
      = state.lockers.length := by
  cases id <;> simp [setDoorNode]

/-- `sync` does not change the door nodes.
Used in `inv_sync`. -/
@[simp] theorem sync_doorNode?
    {state : State} {id : NodeId} :
    (sync state).doorNode? id = state.doorNode? id := by
  cases id <;> rfl

/-- `sync` does not change the list of locker nodes.
Not needed for P1:
it completes the list of what `sync` leaves alone. -/
@[simp] theorem sync_lockers {state : State} :
    (sync state).lockers = state.lockers := rfl

/-- `sync` does not change CC.
Used in `inv_sync`. -/
@[simp] theorem sync_cc {state : State} :
    (sync state).cc = state.cc := rfl

/-- `sync` puts no command on the bus.
Used in `inv_sync`. -/
@[simp] theorem sync_commands {state : State} :
    (sync state).commands = state.commands := rfl

/-- `sync` changes a door body in one way only:
it pulls the bolt in where the coil is on. -/
def Pulled (state : State) (world : World) : Prop :=
  world.lockers.length = state.world.lockers.length
    ∧ ∀ id next, world.door? id = some next →
      ∃ body, state.world.door? id = some body
        ∧ (next = body
          ∨ (next.boltFree = true
            ∧ ∃ node, state.doorNode? id = some node
              ∧ node.door.lockOn = true))

/-- All that `sync` does to the world is `Pulled`.
Used in `inv_sync`
instead of unfolding the fold over the doors. -/
theorem sync_world (state : State) :
    Pulled state (sync state).world := by
  show Pulled state (state.doorIds.foldl _ state.world)
  apply foldl_keeps
  · intro world id pulled
    split
    · rename_i node body found there
      split
      · rename_i on
        refine ⟨by simpa using pulled.1, ?_⟩
        intro other next eq
        by_cases same : other = id
        · subst same
          rw [World.door?_setDoor_self there] at eq
          cases eq
          obtain ⟨old, origin, _⟩ := pulled.2 _ _ there
          exact
            ⟨old, origin, .inr ⟨rfl, node, found, on⟩⟩
        · rw [World.door?_setDoor_ne same] at eq
          exact pulled.2 _ _ eq
      · exact pulled
    · exact pulled
  · exact
      ⟨rfl, fun id next eq => ⟨next, eq, .inl rfl⟩⟩

/-- `statusOf` gives a status sent by that very node,
and for a door it is the current status.
Used in `sync_statuses`. -/
theorem statusOf_spec
    {state : State} {id : NodeId} {status : Status}
    (eq : state.statusOf id = some status) :
    status.sender.node = id
      ∧ ∀ node, state.doorNode? id = some node →
        status = node.status id := by
  cases id with
  | pixhawk =>
    simp only [statusOf] at eq
    split at eq
    · cases eq
    · cases eq
      simp [doorNode?, DriveNode.status]
  | _ =>
    simp only [statusOf, Option.bind_eq_some_iff] at eq
    obtain ⟨node, found, eq⟩ := eq
    split at eq
    · cases eq
    · cases eq
      refine ⟨rfl, ?_⟩
      intro other again
      rw [found] at again
      cases again
      rfl

/-- `sync` adds only the current status of each node. -/
def Published (state : State) (statuses : List Status)
    : Prop :=
  ∀ status ∈ statuses,
    status ∈ state.statuses
      ∨ ∀ node,
        state.doorNode? status.sender.node = some node →
        status = node.status status.sender.node

/-- All that `sync` adds to the statuses is `Published`.
Used in `inv_sync`
instead of unfolding the fold over the nodes. -/
theorem sync_statuses (state : State) :
    Published state (sync state).statuses := by
  show Published state (List.foldl _ state.statuses _)
  apply foldl_keeps
  · intro statuses id old
    split
    · rename_i current eq
      intro status mem
      rcases mem_insertSorted mem with rfl | mem
      · obtain ⟨sender, door⟩ := statusOf_spec eq
        rw [sender]
        exact .inr door
      · exact old status mem
    · exact old
  · exact fun status mem => .inl mem

/-- A view exists only if its three parts exist:
the node, the body and the link.
Every proof about `Inv` starts by taking a view apart
this way. -/
theorem view?_parts
    {state : State} {id : NodeId} {view : View}
    (eq : state.view? id = some view) :
    ∃ node body link,
      state.doorNode? id = some node
        ∧ state.world.door? id = some body
        ∧ state.cc.link? id = some link
        ∧ view =
          { id, node, body, link
          , ccTrip := state.cc.trip
          , counter := state.cc.counter
          , commands := state.commands
          , statuses := state.statuses } := by
  simp [view?, Option.bind_eq_some_iff] at eq
  obtain
    ⟨node, found, body, there, link, known, rfl⟩ := eq
  exact ⟨node, body, link, found, there, known, rfl⟩

end State

end Bay
