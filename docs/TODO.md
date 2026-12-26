# Panteleimon project TODO

Living list. Items marked TBD are unverified or undecided. Last updated: 2026-12-18.

## Locker firmware / Renode simulation
- [ ] Clocking: stay on HSI for now (Nick: low priority); HSE+PLL later (TBD)
- [ ] A1 locker schematic rev C: add pull-downs on the LED MOSFET gates so LEDs do not flash during MCU reset (decided)
- [ ] RC522: choose tag type and MFRC522 library (TBD)
- [ ] Step A: gpio_map.h + stage-1 modules (pin table must match KiCad A1 rev B)
- [ ] Step B: stm32f103.repl adc1/spi2/RCC + Renode External Control server
- [ ] Step C: C# External Control client for Rover Sim (lives in sim/, no separate C# project; decided); list files/classes for approval before code
- [ ] Step D (optional): C client check in Debian VM; needs OK to install Renode in the VM
- [ ] Simulation time model (TBD, Nick: decide later): who drives time, Renode run_for step vs real time, sync with Stride
- [ ] Stand (b): use a standard USB GPIO/DAC module instead of a custom protocol (module choice TBD)

## CC platform
- [ ] CAN-FD: controller vs board (TBD)
- [ ] USB LTE modem vs external router (TBD)
- [ ] USB bug in TI Edge AI image on BeagleY-AI
- [ ] Docs still say BeagleY-AI; target is an industrial TI/Nvidia computer (inferred)

## Firmware-dev queue
- [ ] Python sidewalk CV prototype on the Windows host, then port to C in the VM
- [ ] Video decode + CV + MAVLink in C
- [ ] Reverse MAVLink bridge over UDP
- [ ] Observer/master process design (last in the queue)

## Rover hardware (schematic rev B follow-ups)
- [ ] F1 fuse 40 A is an unsized placeholder (needs motor and Peltier currents)
- [ ] U2/U3 ideal diodes are bare TBD boxes (no FET/control pins, priority not stated)
- [ ] Battery assumed 4S LiFePO4 (inferred)
- [ ] Pixhawk output mapping unchecked
- [ ] Chassis/steering: separate thread

## Backend / ERP / SRS
- [ ] Dynamics 365 Business Central (PanteleimonCorp) prompt review: 5 questions pending
- [ ] SRS v2 review gaps: no Order state machine, payment timing, privacy (see srs-review/panteleimon-srs-v2-review.md)
- [ ] City generation thread

## Misc
- [ ] Dock: docs/components.md update owned by the dock thread
