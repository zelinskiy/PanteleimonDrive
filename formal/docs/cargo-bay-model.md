# Cargo bay formal model

Status: draft for review, 2026-12-24. A first slice of the model runs in Lean and P1 is proved for it, see [../README.md](../README.md). P2 and P3 are not proved yet. There are no generated tables and no C code yet.

The cargo bay is modelled as one transition system: a state, an initial state and a list of allowed steps. Safety properties are to be proved for every reachable state, for any number of lockers and any sequence of faults.

This document is complete on its own and is meant to be read from top to bottom. Further reading:

- [protocol.md](protocol.md): the messages in detail, the reason for each rule, and how the protocol handles each fault
- [references.md](references.md): existing solutions, what is taken from them, what is not, and why
- [roadmap.md](roadmap.md): directions of extension and the work sequence

## Engineering problem

The rover carries medicines in up to 16 lockers behind one hatch. The control software must never open a door at the wrong time, and the rover must never drive with an open bay.

**The hardware**

- Each locker and the hatch has its own STM32F103 controller. All of them share one CAN bus with the companion computer (CC).
- Every door works the same way: a lock pulse releases it, a motor closes it, the lock latches by itself, and one sensor reports "closed and latched".
- A Pixhawk drives the rover. It is not on the CAN bus.

**What makes it hard**

- Any controller can reset at any moment and forget what it was doing.
- Messages can be lost, repeated, delayed or reordered, so CC may act on old news.
- Modules can be swapped, and their number varies from mission to mission.

Tests cannot cover every combination of these faults. Today the firmware has timers but no explicit door states, and it sends no reply over CAN. The safety rules exist only as text in the hardware docs.

**What is needed:** one model of the whole bay with proved safety properties, and control tables for the MCUs and CC generated from that model.

Real temperature, battery range, cryptography, probabilities and exact milliseconds are out of scope. They can enter the model only as ready yes/no answers.

## Solution plan

1. **Describe** each node as a small table: state, event, next state, outputs.
2. **Combine** the nodes, the bus, the physical doors and the faults into one transition system.
3. **Prove** the safety properties in plain Lean 4, for any number of lockers.
4. **Generate** the tables for the MCUs and the permission rules for CC from the model.
5. **Test** what stays outside the proof: the handwritten C code against the model, and the whole chain in Renode and Stride.

```
                     Lean model
      node tables, CC rules, bus, doors and faults
              (properties are proved here)
                         |
                     generated
        +----------------+-----------------+
        |                |                 |
 Hatch and locker    Companion           Tests
       MCUs          computer
 C table and pin     rules for       every state and
 values, run by      commands and    input for C,
 one short C loop    the drive       event sequences
                     permit          for Renode
```

The Pixhawk is one more node with the same message rules. How it runs them is still an open point.

Each part is a known technique, see [references.md](references.md). The order of work is in [roadmap.md](roadmap.md).

## What is proved

| # | Property |
| --- | --- |
| P1 | If CC trusts that a door is closed, the door is latched and its lock coil is off. For a locker this holds as long as its module was not taken out after the confirmation. |
| P2 | If the rover moves or its drive motors are enabled, the hatch is latched, and so is every locker in the mission plan that is not marked [faulty](#faulty-module). |
| P3 | If the hatch motor runs, every locker that is not marked faulty is latched, except a module swapped after its last confirmation. |
| P4 | A door node is never stuck in Releasing or Closing: the timeout step is always possible there. That the timeout really fires is left to the timer. |
| P5 | The generated table equals the model, down to the GPIO pin values. |

P1 to P3 are about safety. They do not promise that a door will open, only that it never opens at the wrong time. A system that does nothing would satisfy them too, so one full scenario is also checked in the model: open the hatch, open a locker, close both, drive.

## State

| Part | Contents |
| --- | --- |
| World | For each door: latched or not. Which module sits in each slot. Rover moving or standing. |
| Door node (hatch, each locker) | Trip counter, last accepted command number, debounce value, door state |
| Pixhawk node | Trip counter, last accepted command number, drive permit |
| CC | Trip counter, message counter, last number sent to each node, what it trusts about each node, faulty marks, hatch hold, mission plan |
| Bus | Every message ever sent |

The bus never forgets a message. A message may be delivered late, twice, out of order or never, so one simple rule covers delay, duplication, reordering and loss.

## Steps

One step happens at a time, in any order. Time is only the order of steps; there are no clocks.

| Step | Who decides |
| --- | --- |
| CC sends a command, grants the drive permit, or marks a module faulty | CC: the only steps it can forbid |
| A node or CC receives a message from the bus | Environment |
| A node reads its debounced sensor, or a timeout or settle time expires | Environment |
| A node sends its status | Environment |
| A latched door opens | Environment, only while its lock coil is on or the settle time after a pulse is running |
| A door is shut by its motor or by hand | Environment |
| The rover starts to move | Environment, only while the drive motors are enabled |
| The rover stops | Environment |
| A node or CC resets and keeps only what is in non-volatile memory | Environment |
| A module is swapped for another one | Environment, only while the hatch is open |
| The operator releases the hatch hold | Environment |

Non-volatile memory holds the trip counter in every node, and the trip counter, mission plan, faulty marks and hatch hold in CC.

## Door node

The hatch and the lockers use the same two automata in a row: debounce, then door. Only the pins differ.

**Debounce** turns the raw sensor into Unknown, Closed or Open. It starts as Unknown after a reset and returns to Unknown when Releasing ends by timeout. After every lock pulse and after every reset it does not report Closed until the settle time has passed. A lock keeps its bolt pulled in for a short time after the pulse, so without this wait a door that can still open would be reported as closed.

**Door** has five states. The outputs depend only on the state.

| State | Lock, motor | Command: open | Command: close | Sensor: closed | Sensor: open | Timeout |
| --- | --- | --- | --- | --- | --- | --- |
| Closed | 0, 0 | Releasing | - | - | Unknown | - |
| Releasing | 1, 0 | - | - | - | Open | Unknown |
| Open | 0, 0 | - | Closing | Closed | - | - |
| Closing | 0, 1 | Releasing | - | Closed | - | Unknown |
| Unknown | 0, 0 | Releasing | Closing | Closed | Open | - |

- A dash means the state does not change.
- Unknown is the state after a reset and after any failure.
- The sensor is read as a level in every cycle, not as a change.
- A command acts once. If it had no effect, CC sends a new one.

**Outside the table.** The [check of the address and number](#protocol) of a command, and the trip counter in flash, work with counters and cannot be table rows. They are written by hand in C, specified as a function in Lean, and compared with it by tests.

## Protocol

CC talks to every node, including the Pixhawk, with the same two messages. CC sends a **command**, and the node answers with a **status**.

| Message | Fields |
| --- | --- |
| Command | Address of the node, number, action |
| Status | Address of the sender, number of the last accepted command, current state |

Two ideas make this safe on a bus that loses, repeats and delays messages:

- **Every command has a growing number.** A node accepts only a number greater than the last accepted one, so an old command can never act after a newer one.
- **Every status repeats the last accepted number.** CC trusts a status only if it carries the number of the last command CC sent to that node, so an old status can never pass for a fresh one.

A node that resets gets a new address, and a CC that resets starts a higher range of numbers. Messages from before the reset are therefore recognised as old. A trip counter is never increased at its maximum: a reset there leaves the module halted, with lock and motor off, and it needs service.

The actions are open, close and confirm for a door, and allow, revoke and confirm for the Pixhawk. Confirm moves nothing: it only asks for a fresh status.

The exact fields and rules, and a walk through each fault, are in [protocol.md](protocol.md).

## CC permissions

| Action | Allowed only if CC trusts that |
| --- | --- |
| Open the hatch | the permit is revoked, the rover stands, and no hatch hold is set |
| Open a locker | the permit is revoked, the rover stands, the hatch is open, and the module is not marked faulty |
| Close the hatch | every locker in the plan that is not marked faulty is closed |
| Allow driving | the hatch is closed, and every locker in the plan that is not marked faulty was confirmed closed after that |

Close for a locker, confirm, revoke and marking a module faulty are always allowed. The second confirmation before driving is needed because a module can be swapped while the hatch is open.

"The rover stands" is a measured speed of zero reported by the Pixhawk node, not only a revoked permit: after a revoke the rover may still roll.

The hatch can be shut by hand at any time, so "the hatch is open" may be out of date when a locker opens. The condition is still needed. A hatch status with the latest number shows that no earlier close command can start the hatch motor any more.

### Faulty module

A module that stops answering cannot confirm anything. CC marks it faulty and goes on with as much of the mission as is still safe.

- CC never sends an open command to a faulty module. If the module answers again, CC may still send it close and confirm.
- CC skips a faulty module when it closes the hatch and when it confirms the lockers before driving.
- The mark lasts until the end of the mission and survives a CC reset.
- Every mark is reported to the operator's control panel as an emergency. The report is outside the model: losing it changes no permission.

A module may fail while its locker is open or in an unknown state. Two things follow.

**On the road** safety rests on the hatch alone: the rover drives only with the hatch latched, and P2 and P3 promise nothing about the faulty locker. This is accepted. A locker that CC still trusted as closed when it set the mark stays latched, because no open command is left on the bus and CC sends no new one. If an open locker door keeps the hatch from closing, the hatch node ends in Unknown by timeout and CC does not allow driving.

**At the next stop** the contents of that locker would be within reach of another customer. So together with such a mark CC sets a hatch hold. While the hold is set, CC sends no open command to the hatch. Only the operator releases the hold from the control panel, and this is also how the hatch is opened at the dock. The hold survives a CC reset. A hatch that is already open is not affected.

The hold is an access rule and not one of P1 to P5. An open command that CC sent to the hatch before the hold may still arrive after it.

## How it is proved

- **One node:** the table is finite, so Lean checks every row.
- **The system:** induction over steps. The invariant holds at the start, and no step breaks it.
- **Any number of lockers:** the invariant speaks about one locker and CC. A step of another locker does not touch it, so one proof covers all.
- **Handwritten code:** the C loop, the number check and the loop over lockers in CC are compared with the model by tests. They are not proved.

The key invariant behind P1: if CC trusts that a door is closed, the door is latched, its lock coil is off, and no message on the bus is an open command that the node would still accept. That is why even a very old status stays true.

## Assumptions

1. A latched door opens only while its lock coil is on, or within the settle time after a pulse. Break-in and the mechanical key are outside the model.
2. A sensor value that is stable for the debounce time is true.
3. A module can be swapped only while the hatch is open.
4. Only modules listed in the mission plan are inserted.
5. Serial numbers are unique, and a trip counter never repeats a value.
6. The Pixhawk node enables the motors only with a permit, and with the motors off a standing rover stays standing.
7. A corrupted message is dropped by the CAN or MAVLink checksum.
8. The register model, the C compiler, start-up code, timers and the handwritten C code are trusted. The handwritten code is tested against the model.
9. Only CC sends commands, and a node sends only its own status. Nothing else on the CAN bus or the MAVLink link forges them, including the service connector and the ground station.
10. While an MCU is in reset or without power, its lock coil and motor are off (gate pull-downs). A hung MCU is reset by its watchdog.
11. The speed reported by the Pixhawk node is true.
12. After a reset CC reads back the mission plan, the faulty marks and the hatch hold that it stored.
13. Only the operator's control panel releases a hatch hold.

## Open points

- How the operator's release of a hatch hold reaches CC, and how CC checks that it is genuine
- Whether the hatch can close over an open locker door
- Order of handling when a command, a sensor value and a timeout arrive in the same cycle
- Whether a Lua script on the Pixhawk can receive these messages and block arming, including forced arming and arming from the ground station
- How the hatch opens after its lock releases (spring or motor)
- Settle time of the real lock after a pulse, to be measured
- A watchdog in the firmware, which assumption 10 needs
- Reading PRESENT for each slot in the next schematic revision, which would remove assumption 4
- Message layout on DroneCAN, since the fields do not fit one 8-byte CAN frame, and the layout of the 32-bit counters
