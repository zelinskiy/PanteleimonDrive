# Protocol in detail

Further reading for the [cargo bay formal model](cargo-bay-model.md#protocol). The main document explains the idea. This one gives the exact fields and rules, the reason for each rule, and what happens under each fault.

## Links

The hatch and locker nodes are on the CAN bus. The Pixhawk node is reached over MAVLink. The fields and rules are the same on both links. The layout of the messages is not chosen yet (TBD): the fields do not fit one 8-byte CAN frame.

Today's firmware uses one-byte commands without a number and sends no reply. This protocol replaces them, see step 7 in [roadmap.md](roadmap.md#work-sequence).

## Fields

| Field | Made of | In |
| --- | --- | --- |
| Address | Serial number of the node, trip counter of the node | Command, status |
| Number | Trip counter of CC, message counter of CC | Command, status |
| Action | See below | Command |
| State | See below | Status |

- A **trip counter** counts starts. It is stored in non-volatile memory and increased before the first message after a start.
- The **message counter** grows with every new command of CC and starts again after a CC reset. It need not be stored.
- Numbers are compared by the trip counter first, then by the message counter.
- Both counters are 32-bit unsigned integers (`UInt32` in the Lean model, `uint32_t` in C). A counter never wraps around. CC sends no command while its message counter is at the maximum, until it restarts with a new trip. A node or CC whose trip counter is at the maximum cannot start again.
- At the maximum a restart leaves the node **halted**: its lock coil and motor are off (the Pixhawk gives no drive permit), it ignores every command and sends no status. A halted CC sends and receives nothing. A halted node stays halted until the module is serviced. The Lean model has this state (`halted`), and a reset at the maximum is a step into it.

The terms come from [AUTOSAR SecOC](https://research.chalmers.se/publication/517815/file/517815_Fulltext.pdf), which uses such counters for the same purpose. Message authentication is left out.

| Node | Actions | State in the status |
| --- | --- | --- |
| Hatch, locker | open, close, confirm | Closed, Releasing, Open, Closing or Unknown |
| Pixhawk | allow, revoke, confirm | Drive permit, and whether the measured speed is zero |

## Rules for a node

1. **Accept a command only if the address is its own and the number is greater than the last accepted one.** The address protects against commands meant for another module or for the time before a reset. The number protects against old and repeated commands.
2. **Record the number of every accepted command**, also when the action changes nothing in the door table. Otherwise an older command could still act later.
3. **Put the last accepted number into every status.**

## Rules for CC

4. **Repeat a lost command with the same number.** If the node has already accepted it, the repeat does nothing.
5. **Trust a status only if it carries the number of the last command sent to that node.** Such a status was sent after the node accepted that command, so the node will refuse every earlier one.
6. **Stop trusting a state at the moment of sending a command that can change it:**

| Command sent | CC stops trusting |
| --- | --- |
| open | "closed" |
| close | "open" |
| allow | "permit revoked" and "the rover stands" |
| revoke | "permit granted" |

## Normal exchange

| Step | Message | CC trusts about the locker |
| --- | --- | --- |
| 1 | CC sends open, number 7 | nothing |
| 2 | The locker accepts 7, releases the door, reports Open with number 7 | open |
| 3 | The customer takes the order, CC sends close, number 8 | nothing |
| 4 | The locker accepts 8 and reports Closing with number 8 | nothing |
| 5 | The lock latches, the locker reports Closed with number 8 | closed |
| 6 | The hatch is closed. CC sends confirm, number 9 | closed, but not yet confirmed after the hatch |
| 7 | The locker reports Closed with number 9 | closed, confirmed after the hatch |

The numbers are only an example. In the real protocol they also carry the trip counter of CC, and the hatch uses numbers from the same sequence.

## What happens under each fault

| Fault | What happens |
| --- | --- |
| A command is lost | No status with its number arrives. CC repeats it with the same number. |
| A status is lost | The node sends its status again, and CC loses only time. |
| A command arrives twice | The second copy has a number that is not greater than the last accepted one and is refused. |
| An old open command arrives after a newer command | Refused by the number. CC trusts "closed" only after the node has accepted a newer command, so an old open command cannot break that trust. |
| An old status arrives late | It carries an old number, so CC ignores it. |
| A node resets | Its trip counter grows, so its address changes and all commands sent before the reset are refused. The door starts as Unknown. CC learns the new address from the next status. |
| CC resets | It trusts nothing and asks every node to confirm. Its trip counter has grown, so its new numbers are greater than all old ones. |
| A module is swapped | The new module has another serial number, so commands for the old one are refused. CC does not see the swap itself. This is why it confirms every locker again after the hatch is closed. |
| A module goes silent | CC gets no status and marks the module faulty, see [Faulty module](cargo-bay-model.md#faulty-module). |
| A message is corrupted | It is dropped by the checksum and becomes a lost message (assumption 7). |
