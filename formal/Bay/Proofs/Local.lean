import Bay.Proofs.Frame

-- One door at a time.
-- For each kind of change a step can make to a `View`,
-- a lemma that the changed view is still good.

namespace Bay

namespace DoorState

/-- The table turns the lock coil on
only for an open command.
So no other input can break `View.Safe`. -/
theorem lockOn_step {door : DoorState} {input : DoorInput}
    (on : (door.step input).lockOn = true) :
    door.lockOn = true ∨ input = .cmdOpen := by
  cases door <;> cases input <;> simp_all [step, lockOn]

/-- The table reaches Closed only from Closed
or by a closed sensor with the coil off.
Used to show that a node reports Closed
only for a latched door. -/
theorem closed_step {door : DoorState} {input : DoorInput}
    (eq : door.step input = .closed) :
    (door = .closed ∧ input ≠ .cmdOpen)
      ∨ (input = .sensorClosed
        ∧ door.lockOn = false) := by
  cases door <;> cases input <;> simp_all [step, lockOn]

end DoorState

/-- "Newer" as plain inequalities,
so that `omega` can compare command numbers. -/
theorem Number.newerThan_some {number last : Number} :
    number.newerThan (some last) = true
      ↔ last.trip < number.trip
        ∨ (number.trip = last.trip
          ∧ last.counter < number.counter) := by
  simp [Number.newerThan]

/-- A node accepts a command
if the address is its own and the number is newer.
Splits the check into two facts for the proofs. -/
theorem accepts_iff
    {own : Address} {last : Option Number}
    {command : Command} :
    accepts own last command = true
      ↔ command.dest = own
        ∧ command.number.newerThan last = true := by
  simp [accepts]

/-- An issued number stays issued
when CC counts one command further.
Used when CC sends a command. -/
theorem Number.issued_next {number : Number}
    {ccTrip counter : UInt32}
    (small : counter < maxCount)
    (issued : number.issued ccTrip counter) :
    number.issued ccTrip (counter + 1) := by
  have := toNat_succ small
  unfold Number.issued at *
  uomega

/-- An issued number stays issued
when CC resets and starts a new trip.
Used in `good_ccResets`. -/
theorem Number.issued_reset {number : Number}
    {ccTrip counter : UInt32}
    (small : ccTrip < maxCount)
    (issued : number.issued ccTrip counter) :
    number.issued (ccTrip + 1) 0 := by
  have := toNat_succ small
  unfold Number.issued at *
  uomega

/-- Only the report "closed" makes CC believe "closed".
Used in `good_hears`
to trace the belief back to a status. -/
theorem Report.closed_of_belief {report : Report}
    (eq : report.belief = .closed) :
    report = .door .closed := by
  cases report with
  | door state => cases state <;> simp_all [Report.belief]
  | drive permit standing =>
    cases permit <;> cases standing <;>
      simp_all [Report.belief]

/-- What `CC.receive` writes into the link of the sender. -/
def Link.hear (link : Link) (status : Status) : Link :=
  let trip := match link.trip with
    | some known => max known status.sender.trip
    | none => status.sender.trip
  let fresh :=
    status.echo.isSome && status.echo == link.sent
  let belief :=
    if fresh
    then status.report.belief
    else link.belief
  { link with trip := some trip, belief }

/-- `CC.receive` changes one link, by `Link.hear`.
Used in `inv_ccReceives`
to reduce the step to one door. -/
theorem CC.receive_eq
    {cc : CC} {status : Status} {link : Link}
    (there : cc.link? status.sender.node = some link) :
    cc.receive status
      = cc.setLink status.sender.node
        (link.hear status) := by
  unfold CC.receive
  rw [there]
  rfl

namespace View

/-- One step of the door table keeps the invariant.
A closed sensor needs a shut door after the settle time.
An open command needs a door that CC does not trust.
The base for commands, sensor scans and timeouts. -/
theorem good_feed {view : View} (good : view.Good)
    (input : DoorInput)
    (shut : input = .sensorClosed →
      view.body.shut = true ∧ view.node.settling = false)
    (refused : input = .cmdOpen → ¬view.Trusted) :
    Good { view with node := view.node.feed input } :=
  { good with
    bolt := by
      intro free
      show (view.node.settling
          || (view.node.door.lockOn
            && !(view.node.door.step input).lockOn)) = true
        ∨ (view.node.door.step input).lockOn = true
      rcases good.bolt free with settling | on
      · simp [settling]
      · cases (view.node.door.step input).lockOn <;>
          simp [on]
    closed := by
      intro eq
      rcases DoorState.closed_step eq with
        ⟨was, _⟩ | ⟨sensor, off⟩
      · exact good.closed was
      · obtain ⟨isShut, settled⟩ := shut sensor
        have returned : view.body.boltFree = false := by
          cases free : view.body.boltFree
          · rfl
          · rcases good.bolt free with settling | on
            · simp [settled] at settling
            · simp [off] at on
        show view.body.latched = true
        simp [DoorBody.latched, isShut, returned]
    safe := by
      intro trusted
      obtain ⟨latched, off, noOpen⟩ := good.safe trusted
      refine ⟨latched, ?_, noOpen⟩
      show (view.node.door.step input).lockOn = false
      cases after : (view.node.door.step input).lockOn
      · rfl
      · rcases DoorState.lockOn_step after with on | opened
        · simp [off] at on
        · exact absurd trusted (refused opened)
  }

/-- Recording the number of an accepted command
keeps the invariant.
A larger last number only makes the node refuse more.
The first half of `good_receive`. -/
theorem good_record {view : View} (good : view.Good)
    {command : Command} (mem : command ∈ view.commands)
    (accepted :
      accepts ⟨view.id, view.node.trip⟩
        view.node.last command = true) :
    Good
      { view with
        node :=
          { view.node with
            last := some command.number } } :=
  { good with
    last := by
      intro number eq
      obtain rfl : command.number = number := by
        simpa using eq
      obtain ⟨dest, _⟩ := accepts_iff.mp accepted
      have here : command.dest.node = view.id := by
        rw [dest]
      rcases good.covered command mem here with
        earlier | ⟨sent, eq, trip, counter⟩
      · exact .inl earlier
      · have bound := (good.sent _ eq).2
        exact .inr ⟨trip, Nat.le_trans counter bound⟩
    safe := by
      intro trusted
      obtain ⟨latched, off, noOpen⟩ := good.safe trusted
      refine ⟨latched, off, ?_⟩
      rcases noOpen with halted | noOpen
      · exact .inl halted
      refine .inr ?_
      intro other otherMem isOpen
      refine Bool.eq_false_iff.mpr fun again => ?_
      obtain ⟨dest, newer⟩ := accepts_iff.mp again
      obtain ⟨_, first⟩ := accepts_iff.mp accepted
      have before := noOpen other otherMem isOpen
      have : accepts ⟨view.id, view.node.trip⟩
          view.node.last other = true := by
        refine accepts_iff.mpr ⟨dest, ?_⟩
        cases last : view.node.last with
        | none => rfl
        | some earlier =>
          rw [last] at first
          rw [Number.newerThan_some] at newer first ⊢
          uomega
      simp [this] at before
  }

/-- A door node receives a command.
While CC trusts the door,
the node refuses every open command on the bus,
so an accepted one cannot break P1.
Used for the rule `doorReceives`. -/
theorem good_receive {view : View} (good : view.Good)
    {command : Command} {next : DoorNode}
    (mem : command ∈ view.commands)
    (live : view.node.halted = false)
    (accepted :
      view.node.receive view.id command = some next) :
    Good { view with node := next } := by
  unfold DoorNode.receive at accepted
  split at accepted
  · rename_i ok
    have recorded := good_record good mem ok
    have refused :
        command.action = .openDoor → ¬view.Trusted := by
      intro isOpen trusted
      rcases (good.safe trusted).2.2 with halted | noOpen
      · rw [live] at halted
        cases halted
      have no := noOpen command mem isOpen
      simp [ok] at no
    split at accepted <;> cases accepted
    · rename_i isOpen
      exact
        good_feed recorded .cmdOpen (by simp)
          (fun _ => refused isOpen)
    · exact
        good_feed recorded .cmdClose (by simp) (by simp)
    · exact recorded
  · cases accepted

/-- A door node reads its sensor.
The debounce passes "closed" on
only for a shut door after the settle time.
Used for the rule `nodeScans`. -/
theorem good_scan {view : View} (good : view.Good) :
    Good
      { view with
        node := view.node.scan view.body.shut } := by
  unfold DoorNode.scan
  split
  · rename_i eq
    refine good_feed good .sensorClosed ?_ (by simp)
    intro _
    revert eq
    unfold debounce
    cases view.body.shut <;> cases view.node.settling <;>
      simp
  · exact good_feed good .sensorOpen (by simp) (by simp)
  · exact good

/-- A door node times out.
Used for the rule `timeout`. -/
theorem good_timeout {view : View} (good : view.Good) :
    Good { view with node := view.node.timeout } :=
  good_feed good .timeout (by simp) (by simp)

/-- The settle time ends.
The bolt must be back by then,
which is an assumption about the hardware.
Used for the rule `lockSettled`. -/
theorem good_settled {view : View} (good : view.Good)
    (returned : view.body.boltFree = false) :
    Good { view with node := view.node.settled } :=
  { good with
    bolt := by
      intro free
      have free : view.body.boltFree = true := free
      simp [returned] at free
  }

/-- A door node resets.
It has a new trip,
and no command on the bus is addressed to it.
Used for the rule `doorResets`. -/
theorem good_reset {view : View} (good : view.Good)
    (small : view.node.trip < maxCount) :
    Good { view with node := view.node.reset } :=
  { good with
    bolt := fun _ => .inl rfl
    closed := by
      intro eq
      cases eq
    commandTrip := fun command mem here => by
      have := good.commandTrip command mem here
      have := toNat_succ small
      show command.dest.trip ≤ view.node.trip + 1
      uomega
    linkTrip := fun trip eq => by
      have := good.linkTrip trip eq
      have := toNat_succ small
      show trip ≤ view.node.trip + 1
      uomega
    statusTrip := fun status mem here => by
      have := good.statusTrip status mem here
      have := toNat_succ small
      show status.sender.trip ≤ view.node.trip + 1
      uomega
    last := by
      intro number eq
      cases eq
    safe := by
      intro trusted
      obtain ⟨latched, _, _⟩ := good.safe trusted
      refine ⟨latched, rfl, .inr ?_⟩
      intro command mem _
      refine Bool.eq_false_iff.mpr fun again => ?_
      obtain ⟨dest, _⟩ := accepts_iff.mp again
      have bound :=
        good.commandTrip command mem (by rw [dest])
      rw [dest] at bound
      have := toNat_succ small
      have : view.node.trip + 1 ≤ view.node.trip := bound
      uomega
  }

/-- A door node refuses to start at the maximum trip.
Its outputs are off, it keeps its trip,
and a halted node refuses every command.
Used for the rule `doorHalts`. -/
theorem good_halt {view : View} (good : view.Good) :
    Good { view with node := view.node.halt } :=
  { good with
    bolt := fun _ => .inl rfl
    closed := by
      intro eq
      cases eq
    last := by
      intro number eq
      cases eq
    safe := by
      intro trusted
      obtain ⟨latched, _, _⟩ := good.safe trusted
      exact ⟨latched, rfl, .inl rfl⟩
  }

/-- The bolt returns.
A latched door stays latched.
Used for the rule `boltReturns`. -/
theorem good_boltReturns {view : View} (good : view.Good) :
    Good
      { view with
        body := { view.body with boltFree := false } } :=
  { good with
    bolt := by
      intro free
      cases free
    closed := by
      intro eq
      have latched := good.closed eq
      simp [DoorBody.latched] at latched ⊢
      exact latched.1
    safe := by
      intro trusted
      obtain ⟨latched, rest⟩ := good.safe trusted
      refine ⟨?_, rest⟩
      simp [DoorBody.latched] at latched ⊢
      exact latched.1
  }

/-- A door opens while its bolt is pulled in.
Such a door is not latched,
so CC does not trust it.
Used for the rule `doorOpens`. -/
theorem good_doorOpens {view : View} (good : view.Good)
    (free : view.body.boltFree = true) :
    Good
      { view with
        body := { view.body with shut := false } } :=
  { good with
    closed := by
      intro eq
      have latched := good.closed eq
      simp [DoorBody.latched, free] at latched
    safe := by
      intro trusted
      have latched := (good.safe trusted).1
      simp [DoorBody.latched, free] at latched
  }

/-- An open door is shut.
It was not latched,
so CC does not trust it.
Used for the rule `doorShuts`. -/
theorem good_doorShuts {view : View} (good : view.Good)
    (isOpen : view.body.shut = false) :
    Good
      { view with
        body := { view.body with shut := true } } :=
  { good with
    closed := by
      intro eq
      have latched := good.closed eq
      simp [DoorBody.latched, isOpen] at latched
    safe := by
      intro trusted
      have latched := (good.safe trusted).1
      simp [DoorBody.latched, isOpen] at latched
  }

/-- CC sends a command to this door.
No status on the bus echoes the new number yet,
so trust can only come from what CC believed before,
and CC drops that when the command is "open".
Used in `inv_ccSends`. -/
theorem good_sendHere {view : View} (good : view.Good)
    {action : Action} {trip : UInt32}
    {commands : List Command}
    (small : view.counter < maxCount)
    (known : view.link.trip = some trip)
    (added : ∀ command ∈ commands,
      command =
          { dest := ⟨view.id, trip⟩
          , number := ⟨view.ccTrip, view.counter + 1⟩
          , action }
        ∨ command ∈ view.commands) :
    Good
      { view with
        link :=
          { view.link with
            sent := some ⟨view.ccTrip, view.counter + 1⟩
            belief :=
              if action.undermines view.link.belief
              then .nothing
              else view.link.belief }
        counter := view.counter + 1
        commands } :=
  { good with
    commandTrip := by
      intro command mem here
      rcases added command mem with rfl | old
      · exact good.linkTrip trip known
      · exact good.commandTrip command old here
    sent := by
      intro number eq
      obtain rfl :
          (⟨view.ccTrip, view.counter + 1⟩ : Number)
            = number := by
        simpa using eq
      exact ⟨rfl, UInt32.le_refl _⟩
    covered := by
      intro command mem here
      rcases added command mem with rfl | old
      · exact .inr ⟨_, rfl, rfl, UInt32.le_refl _⟩
      · rcases good.covered command old here with
          earlier | ⟨number, eq, trip, counter⟩
        · exact .inl earlier
        · have bound := (good.sent number eq).2
          have := toNat_succ small
          exact .inr ⟨_, rfl, trip, by simp only; uomega⟩
    last := fun number eq =>
      Number.issued_next small (good.last number eq)
    echo := fun status mem here number eq =>
      Number.issued_next small
        (good.echo status mem here number eq)
    safe := by
      intro trusted
      rcases trusted with
        belief | ⟨status, mem, here, _, _, echo⟩
      · have still :
            view.link.belief = .closed
              ∧ action ≠ .openDoor := by
          revert belief
          show (if action.undermines view.link.belief
            then Belief.nothing
            else view.link.belief) = .closed → _
          cases action <;> cases view.link.belief <;>
            simp [Action.undermines]
        obtain ⟨latched, off, noOpen⟩ :=
          good.safe (.inl still.1)
        refine ⟨latched, off, ?_⟩
        rcases noOpen with halted | noOpen
        · exact .inl halted
        refine .inr ?_
        intro command mem isOpen
        rcases added command mem with rfl | old
        · exact absurd isOpen still.2
        · exact noOpen command old isOpen
      · have issued := good.echo status mem here _ echo
        have := toNat_succ small
        simp only [Number.issued] at issued
        uomega
  }

/-- CC sends a command to another node.
This door would not accept it,
since the address is not its own.
Used in `inv_ccSends`. -/
theorem good_sendElsewhere {view : View}
    (good : view.Good) {commands : List Command}
    (small : view.counter < maxCount)
    (added : ∀ command ∈ commands,
      command.dest.node ≠ view.id
        ∨ command ∈ view.commands) :
    Good
      { view with
        counter := view.counter + 1
        commands } :=
  { good with
    commandTrip := by
      intro command mem here
      rcases added command mem with other | old
      · exact absurd here other
      · exact good.commandTrip command old here
    sent := fun number eq => by
      have := toNat_succ small
      have := (good.sent number eq).2
      exact ⟨(good.sent number eq).1, by
        show number.counter ≤ view.counter + 1
        uomega⟩
    covered := by
      intro command mem here
      rcases added command mem with other | old
      · exact absurd here other
      · exact good.covered command old here
    last := fun number eq =>
      Number.issued_next small (good.last number eq)
    echo := fun status mem here number eq =>
      Number.issued_next small
        (good.echo status mem here number eq)
    safe := by
      intro trusted
      obtain ⟨latched, off, noOpen⟩ := good.safe trusted
      refine ⟨latched, off, ?_⟩
      rcases noOpen with halted | noOpen
      · exact .inl halted
      refine .inr ?_
      intro command mem isOpen
      rcases added command mem with other | old
      · refine Bool.eq_false_iff.mpr fun again => other ?_
        rw [(accepts_iff.mp again).1]
      · exact noOpen command old isOpen
  }

/-- CC receives a status of this door.
If the status makes CC trust that the door is closed,
the door was already `Trusted` because of this status.
Used in `inv_ccReceives`. -/
theorem good_hears {view : View} (good : view.Good)
    {status : Status} (mem : status ∈ view.statuses)
    (here : status.sender.node = view.id) :
    Good { view with link := view.link.hear status } :=
  { good with
    linkTrip := by
      intro trip eq
      have heard := good.statusTrip status mem here
      cases known : view.link.trip with
      | none =>
        simp [Link.hear, known] at eq
        show trip ≤ view.node.trip
        uomega
      | some before =>
        have bound := good.linkTrip before known
        simp [Link.hear, known, UInt32.max_def] at eq
        show trip ≤ view.node.trip
        split at eq <;> uomega
    safe := by
      intro trusted
      apply good.safe
      rcases trusted with belief | viaStatus
      · simp only [Link.hear] at belief
        split at belief
        · rename_i fresh
          simp at fresh
          exact
            .inr
              ⟨ status, mem, here
              , Report.closed_of_belief belief
              , fresh.1, fresh.2 ⟩
        · exact .inl belief
      · exact .inr viaStatus
  }

/-- CC resets and forgets everything about the door.
With no belief and no sent number
it trusts nothing.
Used in `inv_ccResets`. -/
theorem good_ccResets {view : View} (good : view.Good)
    (small : view.ccTrip < maxCount) :
    Good
      { view with
        link := .blank
        ccTrip := view.ccTrip + 1
        counter := 0 } :=
  { good with
    linkTrip := by
      intro trip eq
      cases eq
    sent := by
      intro number eq
      cases eq
    covered := by
      intro command mem here
      left
      show command.number.trip < view.ccTrip + 1
      have := toNat_succ small
      rcases good.covered command mem here with
        earlier | ⟨_, _, trip, _⟩ <;> uomega
    last := fun number eq =>
      Number.issued_reset small (good.last number eq)
    echo := fun status mem here number eq =>
      Number.issued_reset small
        (good.echo status mem here number eq)
    safe := by
      intro trusted
      rcases trusted with
        belief | ⟨status, _, _, _, isSome, echo⟩
      · cases belief
      · have none : status.echo = none := echo
        simp [none] at isSome
  }

/-- `sync` pulls the bolt in where the coil is on
and publishes the current status of the node.
A current status that would make CC trust the door
says Closed and echoes the last number CC sent,
so no command on the bus is newer than it.
Used in `inv_sync`, which ends every rule. -/
theorem good_sync {view : View} (good : view.Good)
    {body : DoorBody} {statuses : List Status}
    (pulled :
      body = view.body
        ∨ (body.boltFree = true
          ∧ view.node.door.lockOn = true))
    (published : ∀ status ∈ statuses,
      status ∈ view.statuses
        ∨ (status.sender.node = view.id →
          status = view.node.status view.id)) :
    Good { view with body, statuses } :=
  have same :
      view.node.door.lockOn = false →
      body = view.body := by
    intro off
    rcases pulled with eq | ⟨_, on⟩
    · exact eq
    · simp [off] at on
  { good with
    bolt := by
      intro free
      rcases pulled with rfl | ⟨_, on⟩
      · exact good.bolt free
      · exact .inr on
    closed := by
      intro eq
      have closed : view.node.door = .closed := eq
      have off : view.node.door.lockOn = false := by
        rw [closed]
        rfl
      show body.latched = true
      rw [same off]
      exact good.closed closed
    statusTrip := by
      intro status mem here
      rcases published status mem with old | current
      · exact good.statusTrip status old here
      · rw [current here]
        exact UInt32.le_refl _
    echo := by
      intro status mem here number eq
      rcases published status mem with old | current
      · exact good.echo status old here number eq
      · rw [current here] at eq
        exact good.last number eq
    safe := by
      intro trusted
      have safe : view.Safe := by
        rcases trusted with
          belief | ⟨status, mem, here, claim⟩
        · exact good.safe (.inl belief)
        · rcases published status mem with old | current
          · exact
              good.safe (.inr ⟨status, old, here, claim⟩)
          · obtain ⟨report, isSome, echo⟩ := claim
            rw [current here] at report isSome echo
            have closed : view.node.door = .closed := by
              simpa [DoorNode.status] using report
            have last : view.node.last = view.link.sent :=
              echo
            refine
              ⟨ good.closed closed
              , by rw [closed]; rfl
              , .inr ?_ ⟩
            intro command commandMem _
            refine Bool.eq_false_iff.mpr fun again => ?_
            obtain ⟨dest, newer⟩ := accepts_iff.mp again
            have here : command.dest.node = view.id := by
              rw [dest]
            cases sent : view.link.sent with
            | none =>
              have : view.node.last.isSome = true := isSome
              simp [last, sent] at this
            | some number =>
              rw [last, sent, Number.newerThan_some]
                at newer
              have bound := good.sent number sent
              rcases good.covered command commandMem here
                with earlier | ⟨other, eq, same, below⟩
              · uomega
              · rw [sent] at eq
                cases eq
                uomega
      obtain ⟨latched, off, noOpen⟩ := safe
      refine ⟨?_, off, noOpen⟩
      show body.latched = true
      rw [same off]
      exact latched
  }

/-- At the start every door is shut, CC knows nothing
and the bus is empty.
The base case for one door, used in `inv_start`. -/
theorem good_start (id : NodeId) :
    Good
      { id
      , node := .start
      , body := { shut := true, boltFree := false }
      , link := .blank
      , ccTrip := 1
      , counter := 0
      , commands := []
      , statuses := [] } :=
  { bolt := by
      intro free
      cases free
    closed := by
      intro eq
      cases eq
    commandTrip := by
      intro command mem
      cases mem
    linkTrip := by
      intro trip eq
      cases eq
    statusTrip := by
      intro status mem
      cases mem
    sent := by
      intro number eq
      cases eq
    covered := by
      intro command mem
      cases mem
    last := by
      intro number eq
      cases eq
    echo := by
      intro status mem
      cases mem
    safe := by
      intro trusted
      rcases trusted with belief | ⟨_, mem, _⟩
      · cases belief
      · cases mem
  }

end View

end Bay
