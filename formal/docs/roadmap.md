# Roadmap

Further reading for the [cargo bay formal model](cargo-bay-model.md).

## Directions of extension

Safety proofs survive when a change removes behaviour and break when it adds behaviour. All known bad behaviour is therefore in the model from the start.

| Direction | What is added | New property | Existing proofs |
| --- | --- | --- | --- |
| Access control | One more condition for opening a locker | A locker opens only on a valid grant, and each grant works once | Stay valid |
| Temperature | A thermostat automaton next to the door in the same node | The Peltier is off when the hot side overheats or the lower limit is reached. A cold order leaves only when its module reports ready. | Stay valid |
| Current budget | A counter in CC, with a weight per module and a limit from the mission plan | The total current of enabled modules stays under the limit | Stay valid, but the new proof is about a sum, not about one module |
| NFC readers | The same counter with a limit of one | At most one reader is active | Stay valid |
| Clocks | Real durations instead of "a timeout may happen" | Deadlines | Stay valid, new proofs are costly |
| Simple specification | A bay without a network, where a command takes one step | The full model does nothing the simple one forbids | Stay valid |

Four design rules keep these directions open:

- A node is a list of independent automata.
- A CC permission is a list of conditions.
- CC memory errs on the safe side. A module counts as switched on until it confirms that it is off.
- CC relies on what a node promises, not on its table.

Mission planning stays on the server, including the choice of how many cooled modules to carry (about 4 to 8, depending on their size). CC only enforces the limit it receives.

## Work sequence

Each step starts after the previous one is reviewed. There are no dates yet.

| Step | Work | Done when |
| --- | --- | --- |
| 1 | Review this model | The permissions, assumptions and door table are agreed |
| 2 | Agree the list of Lean and C files | The list is approved |
| 3 | Whole system as a runnable Lean model, without proofs: nodes, bus, CC, resets, swaps. Automatic search for errors with 2 and 3 lockers and a bounded number of commands. | The search finds no violation of P1 to P3, and the full scenario (open, hand over, close, drive) runs |
| 4 | Hatch node: debounce, door, GPIO, generated C table, plus an empty thermostat as an extension check | P4 and P5 are proved for the hatch, the C loop passes every state and input, and the thermostat changed no door file |
| 5 | Locker node: the same door with other pins | P4 and P5 are proved for the locker with no new door code |
| 6 | Proofs for the whole system | P1 to P3 are proved for any number of lockers |
| 7 | Protocol in firmware and CC: trip counter, command numbers, status message, faulty mark, watchdog | The hatch and a locker open and close in Renode and Stride through the new protocol |
| 8 | Pixhawk node: check what a Lua script can do, then build the drive permit | The rover does not drive without a permit in simulation |
| 9 | Extensions, one at a time: access, temperature, current budget, NFC | Each new property is proved and the old proofs are unchanged |

Step 3 comes before any firmware because the main risk is in the protocol of the whole system, and errors found there change what a node must do.
