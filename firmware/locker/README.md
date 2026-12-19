# Locker firmware (STM32F103C8)

Target: STM32F103C8 on the A1 locker board (KiCad `hardware/kicad/rover_locker.kicad_sch`, rev B).
Scope of this stage: infrastructure only. The single implemented behaviour is "open locker".

## Behaviour

- CAN1, 500 kbit/s, one acceptance filter: standard 11-bit ID `0x100` (`CAN_ID_OPEN_LOCKER`), data frames only.
- A frame with at least 1 data byte and `data[0] == 1` pulses `LOCK_EN` high for `LOCK_PULSE_MS` (500 ms).
- Everything else (LED, motor, Peltier, NTC, NFC) has drivers or constants but no logic.
- The message format is an assumption (DroneCAN 29-bit identifiers come later).

## Layout

| Path | Purpose |
|---|---|
| `src/gpio_map.h` | KiCad net names to port, pin, polarity |
| `src/board.c/.h` | tick (SysTick 1 ms), clocks, pin setup, ADC1 init, `pin_write`/`pin_read` |
| `src/can.c/.h` | bxCAN init, acceptance filter, polling receive |
| `src/lock.c/.h` | `LOCK_EN` pulse, `LATCH` read with 20 ms debounce |
| `src/led.c/.h`, `motor.c/.h`, `peltier.c/.h` | on/off outputs, no logic |
| `src/ntc.c/.h` | raw ADC read, 8-sample average, no temperature conversion |
| `src/main.c` | init, then every 1 ms: lock update, CAN poll |
| `startup/` | linker script and vector table (own startup code, no SystemInit) |
| `cmsis/` | vendored device and core headers (below) |
| `sim/locker.repl`, `sim/locker.resc`, `sim/STM32F1_ADC.cs` | Renode platform, scenario and the F1 ADC model |

## Build

Needs `arm-none-eabi-gcc` and GNU make (STM32CubeCLT 1.23: `C:\ST\STM32CubeCLT_1.23.0\GNU-tools-for-STM32\bin` and
`C:\ST\STM32CubeCLT_1.23.0\Make\bin` in `PATH`).

```
make
```

The build uses `-Wall -Wextra -Werror`. Output: `build/locker.elf`.

## Run in Renode (Windows host)

Run from this directory. Renode 1.17.1 (`C:\Program Files\Renode`):

```
renode.exe --disable-xwt --console sim/locker.resc
```

The script compiles `sim/STM32F1_ADC.cs` (`include`), creates machine `locker`, loads the ELF, creates a CAN hub with `can1` and the External Control CAN bus
`external_client_bus`, and starts the External Control server on TCP port 3344 (TBD, variable `$port`).
It does not start the emulation: time advances only through `RunFor` from the client (`sim/ExternalControl`).

## Vendored headers (`cmsis/`, unmodified)

- `stm32f103xb.h`, `stm32f1xx.h`, `system_stm32f1xx.h`, `system_stm32f1xx.c`:
  https://github.com/STMicroelectronics/cmsis_device_f1, tag v4.3.5 (commit 8a76309ed1250d817e9c888c4417171d2ba3ba63), BSD-3-Clause (in the file headers).
- `core_cm3.h`, `cmsis_compiler.h`, `cmsis_gcc.h`, `cmsis_version.h`, `mpu_armv7.h`:
  https://github.com/ARM-software/CMSIS_5, tag 5.9.0, Apache-2.0 (`LICENSE-ARM.txt`).

`system_stm32f1xx.c` is vendored but not compiled (HSI 8 MHz, no PLL, no `SystemInit`).

## Unverified and TBD

- `LOCK_PULSE_MS` (500 ms) is a placeholder until the solenoid is chosen.
- CAN ID `0x100` and payload format are assumptions.
- CAN timing assumes 8 MHz bus clock (HSI, prescaler 1, 13+2+1 time quanta, 87.5 % sample point). The internal
  oscillator is not accurate enough for a real bus (HSE needed on hardware, TBD).
- ADC: Renode 1.17.1 has no F1 ADC model (the stock `STM32_ADC` has the F4 layout and no `IADC`), so `sim/STM32F1_ADC.cs`
  is an own model with `IADC`, written from RM0008 register layout and `cmsis/stm32f103xb.h` (inferred, not compared with
  silicon). Modelled: ADON, CAL/RSTCAL (clear after 10 us), SWSTART with EXTTRIG=1 and EXTSEL=111, regular sequence
  SQR1-3 with scan, 12-bit DR with ALIGN, EOC cleared by DR read, EOCIE interrupt, 18 channels, Vref 3.3 V (TBD).
  Conversion is instantaneous and ignores sample time. Not modelled (logged or ignored, TBD): injected group, DMA,
  analog watchdog, continuous mode, dual mode, external triggers, temperature sensor, Vrefint.
- `ntc_raw[3]` and the 100 ms sampling in `main.c` (`NTC_SAMPLE_PERIOD_MS`, TBD) exist only so the simulation can
  read the ADC result over the system bus; there is still no temperature conversion.
- `spi2` uses `STM32SPI` with `series: STM32Series.F4` (Renode has no F1 series, inferred compatible); unused for now.
- `rcc` is a plain memory block in the platform (read-back only, no clock behaviour).
- Faults and unused interrupts loop in `Default_Handler` (no fault reporting yet).
- NFC and the other connected pins are constants only (`gpio_map.h`); NFC_IRQ and NFC_RST active levels are TBD.
- RGB LED MOSFET gates have no pull-downs in rev B (hardware todo for rev C).
