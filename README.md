# PanteleimonDrive

Panteleimon: a rover that delivers medicine in a bay of lockers, and a dock that
charges and pre-cools it. This repo holds the design documents and the hardware
schematics.

## Contents

| File | What it is |
|---|---|
| [docs/components.md](docs/components.md) | Component decisions and open points (power budget, cooling, charging are still TBD) |
| [docs/simulation.md](docs/simulation.md) | Camera and lidar simulation scheme |
| [hardware/kicad/rover_vehicle.kicad_sch](hardware/kicad/rover_vehicle.kicad_sch) | Rover: Pixhawk, companion computer, LTE/GNSS, lidar, camera, battery, hatch, lights, bay backplane |
| [hardware/kicad/rover_locker.kicad_sch](hardware/kicad/rover_locker.kicad_sch) | A1 locker module: MCU, lock, motor, Peltier, NFC |
| [hardware/kicad/rover_dock.kicad_sch](hardware/kicad/rover_dock.kicad_sch) | Dock: charging pad, AC/DC supply, controller with LTE |

Values not yet calculated are marked TBD on the schematics.

`hardware/spare/` holds files that are unlikely to be used (an optics sketch).
