# Formal model of the cargo bay

A Lean 4 model of the rover cargo bay (hatch, lockers, companion computer, Pixhawk) and, later, the proofs of its safety properties.

Status: a first slice of the model runs and is searched for errors (step 3 of the roadmap). P1 is proved for this slice, for any number of lockers. P2 and P3 are not proved yet. There are no generated tables and no C code yet.

## Documents

Start with [docs/cargo-bay-model.md](docs/cargo-bay-model.md), which is meant to be read from top to bottom. Further reading:

- [docs/protocol.md](docs/protocol.md): messages, rules and faults in detail
- [docs/references.md](docs/references.md): existing solutions, what is taken and what is not
- [docs/roadmap.md](docs/roadmap.md): directions of extension and the work sequence

## Code

Plain Lean 4 without Mathlib. The version is pinned in `lean-toolchain`.

| File | Contents |
| --- | --- |
| `Bay/Door.lean` | Door table, lock and motor outputs, debounce |
| `Bay/Protocol.lean` | Address, number, command, status, the rule for accepting a command |
| `Bay/Node.lean` | Door node (hatch and locker) and Pixhawk node |
| `Bay/CC.lean` | What CC remembers, the permission table, sending and receiving |
| `Bay/World.lean` | The physical doors and the rover |
| `Bay/System.lean` | The whole state, the list of steps, what each step does |
| `Bay/Props.lean` | P1, P2 and P3 as functions that check one state |
| `Bay/Search.lean` | The search over all orders of steps, and the delivery scenario |
| `Bay/Semantics.lean` | The steps as inference rules (`Trans`), the reachable states (`Reachable`), and the proof that the rules agree with `apply` in `Bay/System.lean` |
| `Bay/Invariant.lean` | The invariant behind P1 |
| `Bay/Proofs/Frame.lean` | Small facts about lists, `sync` and the setters |
| `Bay/Proofs/Local.lean` | Each kind of change keeps the invariant of one door |
| `Bay/Proofs/P1.lean` | Every rule keeps the invariant of the whole system, and the theorem `p1_holds` |
| `Bay/Table.lean` | The decisions of the door node as tables, each with a theorem that it agrees with the model |
| `Main.lean` | The command-line program |
| `Gen.lean` | The program `gen`: prints the tables and the test vectors as C |

## Run

Install the Lean version manager once. On Windows, in PowerShell:

```
curl -O --location https://elan.lean-lang.org/elan-init.ps1
```

```
powershell -ExecutionPolicy Bypass -f elan-init.ps1
```

```
del elan-init.ps1
```

Then, in this folder (the first run downloads Lean and builds the program):

```
lake exe bay
```

The search expands states in parallel and merges them in one thread, so the result does not depend on the number of cores. It prints a progress line about every 5 seconds. The run takes about 2 to 3 minutes and 1.5 GB of memory (measured on Linux, 4 cores, Lean 4.35.0). It prints three checks and ends with exit code 0 if all of them pass:

1. **Delivery.** One delivery with two lockers runs step by step: open the hatch, open locker 0, close both, drive. This shows that the rules allow a normal delivery.
2. **All runs with one locker.** Every order of steps is tried, with any number of commands. Two searches: at most 2 undelivered commands and no resets, then at most 1 undelivered command and 1 reset.
3. **Around the delivery with two lockers.** Every run that leaves the delivery at any of its steps and goes on for at most 5 steps, with at most 2 undelivered commands and 1 reset.

A violation is printed with the shortest list of steps that leads to it.

Other limits can be tried:

```
lake exe bay all 1 2 1
```

```
lake exe bay around 6 2 1
```

The arguments of `all` are lockers, undelivered commands and resets. The arguments of `around` are steps, undelivered commands and resets.

## Proofs

The steps of the model are also written as inference rules. `Trans state step next` in `Bay/Semantics.lean` has one rule for each kind of step, and `Reachable lockers state` is every state the system can get into with that number of lockers.

Proved for any number of lockers and for runs of any length, with any number of commands and resets:

- `trans_iff_apply`: the rules allow exactly the steps that the function `apply` allows, so the search and the proofs speak about the same system.
- `p1_holds`: P1 holds in every reachable state.

Trip and message counters are `UInt32`, as `uint32_t` will be in the firmware. A counter is never increased at its maximum: CC sends nothing while its message counter is at the maximum, and at the maximum trip a reset halts the node or CC. A reset at the maximum trip is a step into a halted state instead: a halted door node has its lock coil and motor off (the Pixhawk gives no permit), takes no step except the physical ones, and publishes no status. A halted CC sends and receives nothing and keeps what it remembered. A halted module stays halted until it is serviced. The firmware has to do the same.

P1 alone does not survive a step, so the proof goes through a stronger statement, the invariant in `Bay/Invariant.lean`. Its main line: if CC trusts that a door is closed, or a status on the bus would make it trust so, then the door is latched, its lock coil is off, and the node would refuse every open command that is on the bus.

Lean checks the proofs when the project is built:

```
lake build
```

The build fails if a proof is wrong or incomplete. The proofs contain no `sorry` and use only the three standard axioms of Lean (`propext`, `Classical.choice`, `Quot.sound`).

The theorem is about the model, with everything listed under "What this slice leaves out". The assumptions about the hardware are part of the rules: for example, a shut door opens only while its bolt is pulled in.

Not proved yet: P1 for the Pixhawk, P2 and P3.

## Generated C

The door node of the firmware is `firmware/bay/src/door_node.c`. Every decision in it comes from tables that `Bay/Table.lean` defines and `gen` prints into `firmware/bay/generated/`. The files there are generated and are not edited by hand.

Print the tables and the test vectors from `formal/`:

```
lake exe gen ../firmware/bay/generated
```

Build and run the test from `firmware/bay/`, with any C11 compiler:

```
cc -std=c11 -Wall -Wextra -Isrc -Igenerated tests/test_door_node.c src/door_node.c generated/door_table.c -o build/test_door_node
```

```
build/test_door_node
```

The test runs every vector through `door_node.c` and prints the number of vectors, or the first one that differs. A vector is a node before, one step with its arguments, and the node after or "refused". The vectors are made by running the model functions, for every door state, `settling` and `halted`, with the numbers 0, 1, max-1 and max and with addresses that are right and wrong.

What is proved, what is tested, and what is neither:

- **Proved.** The tables agree with the model for all inputs: the door table, the lock and motor outputs, the debounce table, the accept table (against `accepts`, for every own address, last number and command), and the node functions built from the tables (`feedT`, `receiveT`, `scanT`) against `feed`, `receive` and `scan`. `p1_holds` is about the model.
- **Tested.** `door_node.c` against the vectors. The conditions of the step functions that `apply` puts on a node (`tryReceive`, `tryScan`, `tryTimeout`, `trySettled`, `tryStatus` and `restart` in `Bay/Table.lean`) are tested through the vectors only. The proof that they are the node's part of `apply` is not written.
- **Neither.** The C compiler, the printing in `Gen.lean`, and the future glue: the main loop, GPIO, CAN, the timers and the storage of the trip counter. The names of the nodes are numbers in C, and the code `idCode` in `Gen.lean` is the only link.

## What is checked

- **P1.** If CC trusts that a door is closed, the door is latched and its lock coil is off. Also proved, see above.
- **P1 for the Pixhawk.** If CC trusts that the rover is stopped, the permit is revoked and the rover stands. This check is not in the document yet.
- **P2.** If the rover moves or has a drive permit, the hatch and every locker are latched.
- **P3.** If the hatch motor runs, every locker is latched.

## What this slice leaves out

Compared with [docs/cargo-bay-model.md](docs/cargo-bay-model.md):

- Module swap, faulty marks and the hatch hold are not modelled. Without module swap the second confirmation of the lockers before driving is not needed, so it is left out too.
- The serial number of a node is its place in the bay.
- The debounced value is computed from the sensor in each cycle and is not stored.
- A node puts a status on the bus after every change. A real node sends fewer, and delivery is never forced, so the model allows more behaviour than the hardware, never less.
- The drive motors are enabled exactly while the Pixhawk node holds a permit.

## Limits of the search

- The search is not a proof. It covers every run within its limits and nothing beyond them. For P1 the proof removes these limits.
- The search over all runs with two lockers did not finish: it was stopped after 14 minutes at 6.7 GB, and the number of states is not known. Two lockers are covered only around the delivery.
- To keep the number of states small, `Bay/Search.lean` drops messages that can never matter again and renumbers the rest. The reasons are given in the comments there and are not proved. They rely on three rules of the protocol: a status is trusted only if it echoes the last number sent, an address contains the trip counter, and numbers only grow. A change to one of these rules must be tested with the reduction switched off.

The search itself was checked on 2026-12-24 with ten deliberately broken rules, for example "CC keeps trusting closed after it sends open" and "the hatch may close while a locker is not confirmed". Each one was reported as a violation. Two of them touch the rules named above and were caught only with the reduction switched off.
