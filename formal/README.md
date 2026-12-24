# Formal model of the cargo bay

A Lean 4 model of the rover cargo bay (hatch, lockers, companion computer, Pixhawk) and, later, the proofs of its safety properties.

Status: a first slice of the model runs and is searched for errors (step 3 of the roadmap). There are no proofs, no generated tables and no C code yet.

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
| `Main.lean` | The command-line program |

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

## What is checked

- **P1.** If CC trusts that a door is closed, the door is latched and its lock coil is off.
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

- The search is not a proof. It covers every run within its limits and nothing beyond them.
- All runs with two lockers do not fit in memory with this simple search: it was stopped at 6.7 GB. Two lockers are covered only around the delivery.
- To keep the number of states small, `Bay/Search.lean` drops messages that can never matter again and renumbers the rest. The reasons are given in the comments there and are not proved. They rely on three rules of the protocol: a status is trusted only if it echoes the last number sent, an address contains the trip counter, and numbers only grow. A change to one of these rules must be tested with the reduction switched off.

The search itself was checked on 2026-12-24 with ten deliberately broken rules, for example "CC keeps trusting closed after it sends open" and "the hatch may close while a locker is not confirmed". Each one was reported as a violation. Two of them touch the rules named above and were caught only with the reduction switched off.
