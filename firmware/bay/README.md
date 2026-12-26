# Bay (hatch) firmware (STM32F103C8)

Target: body node U18 of the rover (KiCad `hardware/kicad/rover_vehicle.kicad_sch`). Scope: the hatch magnetic latch,
the closing motor and the closed-sensor (reed). One CAN message only. The folder name `bay` is TBD.

## Behaviour

- CAN1, 500 kbit/s, one filter: standard ID `0x110` (`CAN_ID_HATCH_COMMAND`), data frames only.
- `data[0] == 1` (open): the motor stops and `HAT_LOCK_CMD` goes high for `LATCH_PULSE_MS` (500 ms).
- `data[0] == 0` (close): `HAT_SERVO` goes high until the reed reports closed (20 ms debounce) or `CLOSE_TIMEOUT_MS` (5 s) passes.
  Ignored when the hatch is already closed.

## Build and run

Shares `cmsis/`, `startup/`, `src/` (`can`, `pin`, `tick`), `common.mk` and the Renode platform with `../locker` through `../common` (no copies). Common TBD (HSI clock, CAN timing, ADC model limits) are listed in `../locker/README.md`.

```
make
```

Renode (from this directory), then the client scenario `bay` (fourth argument):

```
renode.exe --disable-xwt --console sim/bay.resc
dotnet run --project ../../sim/RenodeExternalControl/Demo -- 127.0.0.1 3344 x bay
```

Expected: `latch pulse: 499.9 ms`, `close motor: ran ... ms, stopped by reed`.

## Unverified and TBD

- Port and pin numbers are an assumption: the schematic names the nets only. `HAT_LOCK_CMD` PB0, `HAT_SERVO` PA8, `HAT_CLOSED_IN` PB5 (pull-up, 0 = closed).
- `HAT_SERVO` is driven as on/off here; the schematic shows a servo (PWM), TBD.
- CAN ID `0x110`, `LATCH_PULSE_MS`, `CLOSE_TIMEOUT_MS` are placeholders.
- Heaters, projector, NTC and servo current monitor of the body node are not implemented (nets not mapped).
- Simulation platform is `../common/sim/stm32f103.repl`, so the unused ADC, SPI and other peripherals exist; machine name is `bay`.
