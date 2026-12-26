# References

Further reading for the [cargo bay formal model](cargo-bay-model.md).

The model combines known ideas. No existing tool is used as a dependency, because none found so far goes from a plain Lean 4 proof to a table for an STM32F103. That search was quick, not exhaustive.

## Used

| Solution | What we take | What we leave, and why |
| --- | --- | --- |
| PLC scan cycle, Moore machine \* | Read inputs, one table step, write outputs. Outputs depend only on the state. | Nothing |
| [Verdi](http://jamesrwilcox.com/NetworkSemantics.html) (Coq) | Nodes as an initial state plus handlers, with the network described separately | The framework itself: it is for Coq |
| Event-B \* | Events with a guard and an action, invariants, refinement | The tools: not Lean, and no table output for our case |
| [AUTOSAR SecOC](https://research.chalmers.se/publication/517815/file/517815_Fulltext.pdf) | Trip counter and message counter | Message authentication: the hardware docs rule out per-locker cryptography |
| [Black channel](https://www.phoenixcontact.com/en-us/black-channel-principle) (industrial safety) | The list of bus errors as a checklist | Watchdogs on message delay: the model has no clocks |
| [COPPILOT](https://www.clearsy.com/en/offers/open-and-close-the-platform-screen-doors-coppilot/), metro platform doors (B method, SIL3) | Opening a door in error is the main hazard. Precedent for proving door control formally. | The product: closed and made for rail |
| Supervisory control theory \* | CC only forbids the steps it controls. Permissions follow from the safety rules. | Automatic synthesis: it needs a fixed number of lockers |
| [ST AN2594](https://www.st.com.cn/resource/en/application_note/an2594-eeprom-emulation-in-stm32f10x-microcontrollers-stmicroelectronics.pdf) | EEPROM emulation in flash for the trip counter, including power loss during a write | Nothing |
| [Cedar](https://arxiv.org/abs/2407.01688) (AWS) \* | Random tests that compare handwritten code with the Lean model: the C loop, the number check, the loop over lockers in CC | Nothing |

## Possible later

| Solution | Possible use | Why not now |
| --- | --- | --- |
| [DroneCAN hardpoint messages](https://dronecan.github.io/Specification/7._List_of_standard_data_types) | Standard command and status for a latch | They have no field for a trip counter or a command number |
| Timed automata, UPPAAL \* | Proofs about deadlines | The model has no clocks |

## Not used

| Solution | Why not |
| --- | --- |
| [LeanMachines](https://github.com/lean-machines-central/lean-machines) | Needs Mathlib, is in alpha, and describes no code generation |
| [Veil](https://github.com/verse-lab/veil) (Lean 4) | Needs the external solvers z3 and cvc5, and describes no code generation |
| [Eclipse ESCET CIF](https://eclipse.dev/escet/cif/tools/codegen/c99.html) \* | Generates C99 from automata, but works outside Lean and on a fixed set of components |
| Choreographies, for example [hacc](https://arxiv.org/abs/2303.03972) \* | Derive nodes from a global protocol. We build bottom-up, which is simpler with message loss. |
| IronFleet \* | Same layering idea as Event-B, but in Dafny with an SMT solver, and with much larger proofs |
| [Lean on ESP32-C3](<https://leanprover-community.github.io/archive/stream/270676-lean4/topic/Lean.20on.20a.20RISC-V.20microcontroller.20(ESP32-C3).html>) | Runs the Lean runtime on the chip. An early proof of concept, too heavy for an STM32F103. |
| Linear feedback control, u = -Kx \* | For continuous quantities. Doors are discrete, and the Peltier is switched on and off. |

\* Described from general knowledge, not checked against the source for this document.
