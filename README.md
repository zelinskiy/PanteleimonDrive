# PanteleimonDrive

Embedded part of Panteleimon. First slice: two emulated boards joined by the TELEM2 UART.

    companion (STM32N6 role)                autopilot stub (Pixhawk role)
    FreeRTOS, fake vision        USART2     mimics failsafe and guided timeout
    PB0 lights, PB1 lock       <-MAVLink->  NOT ArduRover
    USART3 console                          USART3 console

## Run it (prebuilt firmware, only Renode needed)

From this folder:

    renode renode/panteleimon.resc

Type `start` in the Renode monitor. Two console windows open.

| Window | Key | Effect |
|---|---|---|
| companion | `o` | toggle an obstacle |
| companion | `h` | toggle a hung vision pipeline |
| companion | `u` | pulse the lock for 3 s (refused while driving) |
| companion | `l` | toggle lights |
| autopilot | `g` | operator re-selects GUIDED after HOLD |

Automated tests:

    renode-test tests/panteleimon_drive.robot

## Build

Needs `arm-none-eabi-gcc` with newlib, CMake 3.20+, Ninja or Make, Git.
The first configure downloads FreeRTOS V11.1.0 and the MAVLink C headers.

    cmake -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake
    cmake --build build

To run your build instead of `prebuilt/`, copy the two `.elf` files there.

## Rules the firmware follows

1. Heartbeat (1 Hz) is sent only while vision results are younger than 500 ms.
2. Velocity (5 Hz) is sent only if the autopilot is heard, armed and in GUIDED.
3. The companion never changes the autopilot mode.
4. The lock is energised only during an unlock pulse.

## What is not real

- **Chip:** STM32H743 (Cortex-M7) stands in for the STM32N6 (Cortex-M55). Memory map,
  clocks, startup and security setup will differ on the N6.
- **UART:** CTS/RTS and baud timing are not exercised. GPIO pin muxing is omitted,
  so this firmware will not drive the UART pins of a real board.
- **Autopilot:** a stub. ArduPilot SITL is the way to test against real ArduRover.
- **Not started:** camera, ISP, NPU, H.264, USB/modem, VPN, audio.

## Hardware notes

- ArduPilot counts GCS-failsafe heartbeats only from `MAV_GCS_SYSID` (default 255),
  and the failsafe is disabled by default. See `ardurover/companion.parm`.
- It also never triggers if no heartbeat was ever received.
- A magnetic lock holds only while powered. With a pull-down on the MOSFET gate, a reset
  or power loss releases it. For medication, consider a fail-secure latch that needs
  power to open; rule 4 assumes one.
- Server-link loss (VEH-005) is not covered by the heartbeat: the companion can be
  healthy while the 5G link is down, so it needs its own timer.
