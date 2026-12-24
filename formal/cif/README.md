# CIF visualisation, stage 1: one door

Visualisation only. No comparison with the Lean model, no checks.
Source: `formal/docs/cargo-bay-model.md`, sections "Steps" and "Door node".

Files:

- `door.cif` - two automata, `debounce` then `door`, plus the SVG mappings.
- `door.svg` - picture: door, lamps (lock coil, motor, debounced level, settling), state texts, buttons.

## Run (ESCET 14.0.0)

The launcher breaks on the space in "Program Files", so use the short path.
Run from the repository root. Open the interactive SVG simulation:

```
C:\PROGRA~1\ESCET\bin\cifsim.cmd formal\cif\door.cif -i svg --gui=on
```

Click a button to fire that input event. Right-click the picture and choose "Reset simulation" to go back to the start.
Events that are not enabled in the current state are ignored with a warning on the console.

## Model

Inputs (clickable, uncontrolled): `raw_closed`, `raw_open`, `settle_done`, `timeout`, `reset`, `cmd_open`, `cmd_close`.
Internal (fired by `debounce`, chosen automatically): `sensor_closed`, `sensor_open`.

Door table: exactly the 5x5 table of the doc. Outputs: `door.lock_coil` is true in Releasing, `door.motor` is true in Closing.

## Assumptions (inferred)

1. One door only; hatch and lockers share it.
2. A dash in the table is a self-loop for `cmd_*` and `timeout` (the click is accepted and changes nothing). For `sensor_*` a dash means the event is disabled; this avoids endless no-op steps in the simulator.
3. The door reads the debounced level as an event: `debounce` offers `sensor_closed` in Closed and `sensor_open` in Open, and offers nothing in Unknown.
4. A lock pulse is the door entering Releasing, i.e. `cmd_open` in Closed, Closing or Unknown (`door.pulse`). It sets `settling` and drops a Closed level to Unknown.
5. While `settling`, `raw_closed` does not give Closed (stays Unknown, or goes Open -> Unknown). `raw_open` is always reported at once. `settle_done` only clears `settling`; Closed needs a following `raw_closed`.
6. `reset` sets `settling` and sends both automata to Unknown. Initial state is the same.
7. `timeout` sends `debounce` to Unknown only when the door is in Releasing (the doc says so for "Releasing ends by timeout"). A timeout in Closing sends the door to Unknown but does not change `debounce`.
8. `settle_done` can come at any time, also when nothing is settling (no effect).
9. The doc gives no time or ordering between the events; any click order is allowed.
