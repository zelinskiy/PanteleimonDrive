#### Components overview
 
* Actors:
  - Pharmacist User, packing and loading rovers, small fixes (e.g. re-seating
    a disconnected charging connector)
  - Customer (patient or registered caregiver), receives the package
  - Control Panel User (aka service guy) for setup, problem solving and
    module maintenance (firmware, replacement)
  - Server for scheduling and making small decisions
  - Rover Vehicle, working horse for delivery
  - UAV drone for problem solving assistance (e.g. when vehicle camera is down),
    #TODO: to be specified later in the SRS
 
* Sides: Server, Pharmacy (incl. dock), Vehicle, UAV (described below)
 
* Software details (scheduling, tokens, customer notification, state machines)
  are in the separate SRS. This document covers hardware and the CC/AR split.
 
#### Navigation concept
 
* Survey run: a human operator drives through all streets of the operational
  area once. Recorded: precise GNSS positions (RTK-grade, same GNSS hardware
  class as the rover; accelerometer/IMU data may refine them) and the frontal
  camera video (transmitted to the server).
* Result: a reference path per street, stored on the server and used for
  missions.
* Runtime: AR follows the reference path (GNSS + IMU + odometry). CC corrects
  on the fly from camera and lidar data by sending steering/velocity setpoints
  or a lateral offset to AR. Exact interface TBD. AR keeps ownership of driving
  and safety.
* Obstacle sensing:
  - Ultrasonic sensors go directly to AR. The ultrasonic stop path must work
    without CC.
  - 2D lidar goes to CC, which processes it and feeds obstacle distances to AR
    (MAVLink).
  - Downward-facing ranger (curbs, drop-offs) goes to CC, which reports to AR.
  - Camera data is processed on CC (path correction, QR codes).
 
#### Vehicle side
* Components:
  - CC:  Embedded Linux companion computer (SoC/SBC with CAN interface).
    Runs the vehicle adapter, video encoding/streaming, CV (QR codes, path
    correction), lidar/ranger processing, LTE/VPN, MAVLink forwarding, NTRIP
    client (forwards corrections to AR), DroneCAN master for the BAY and the
    colour/identity logic of the lockers. Soft real-time only.
  - AR:  ArduRover prebuilt controller. Owns driving, odometry, failsafe and
    the safety lights (see LGT). Not connected to the BAY buses.
  - LTE: LTE modem (4G for prototype, later 5G). Its GNSS is not used for
    navigation.
  - GNSS: Separate multiband RTK-capable GNSS module (ZED-F9P class) on AR,
    with an external compass on a mast, as far as possible from the magnetic
    locks, motors and Peltier cabling. Compass calibration in place with all
    loads active. RTK corrections (NTRIP) are fetched by CC over LTE and
    forwarded to AR as MAVLink RTCM data. Option for later: dual-GNSS heading
    instead of compass.
  - CAM: Frontal camera (QVGA or VGA, resolution to be confirmed for path
    correction) -- face detection will be an overkill, but reads QR codes
    (loading and handover mode, see BAY)
  - GMB: Optional camera gimbal (will allow to reduce dead angles)
  - LDR: Cheap 2D spinning lidar, front-mounted, on CC via UART.
  - USS: A couple of ultrasonic sensors, front, connected directly to AR.
  - RNG: Cheap downward-facing ranger on CC (I2C).
  - BAY: Array of modular lockers (separate component, up to 16 lockers)
  - HAT: Big hatch, see BAY section. Servo on a DroneCAN servo node (current
    telemetry for stall detection); lock driver and hatch-closed sense on the
    same node (TBD).
  - CHG: Conductive charging contacts, low on the vehicle, spring-loaded.
    BMS that blocks charging below 0 degC (heater for the pack or a heated dock
    shelter). Power path (ideal-diode/OR-ing) so the dock supply can feed the
    bay bus (precool) without cycling the battery. Charger on board (BMS
    controlled) or off board: TBD.
  - LGT: Signal lights and forward projector light. Safety lights (headlight,
    hazard) on AR outputs, so they work without CC (relay/servo outputs,
    NeoPixel/ProfiLED strings, Lua scripting; turn-signal logic needs a script,
    to be verified). Comfort/status patterns (e.g. "arrived") from CC.
    Projector: constant-current driver with thermal cutoff, no visible PWM
    flicker for the camera. Legal requirements for lighting: TBD.
  - SPK: Speaker for signalling -- do we need voice/music or just a buzzer?
    (TBD). Also used for non-colour feedback (e.g. wrong package).
* Communication:
  - Server <-> vehicle: MAVLink 2 with a custom dialect over the LTE tunnel
    (VPN). Commands carry a command ID with explicit ACK/NACK and retries;
    heartbeat gives link-loss detection. The server-side gateway translates to
    domain events. Video is a separate stream (protocol TBD).
  - CC <-> AR: MAVLink over UART.
  - CC <-> BAY: DroneCAN (dynamic node ID allocation by CC, node info with
    model and serial). Bus layout, e.g. one bus per row: TBD.
  - CC interfaces, kept minimal: CAN (BAY), UART (AR, lidar), USB (LTE), camera
    interface, I2C (ranger), 4 GPIO (power gating, see BAY). No SPI needed:
    cheap 2D spinning lidars are typically UART or USB devices.
  - AR inputs: GNSS + compass, ultrasonic sensors, MAVLink from CC.
  - Security: standard measures are sufficient for now (Linux, LTE/VPN tunnel).
    No per-locker asymmetric crypto. Trust boundary = vehicle interior + tunnel.
    Unlock/QR tokens are issued by the server (one-time, short expiry).
    Hardening is deferred, see "Deferred".
* BAY: Modular locker component
  - Hot swapping
  - Consist of 2 rows, each 8 lockers max.
  - Locker sizes: A1=1x1, A=2x1, A4=4x1, A8=8x1, B2=2x2, B4=4x2, B8=8x2
  - Multi-slot modules signal presence with a single PRESENT pin at a reference
    slot (e.g. slot (1,1) for a 2x2). The configuration is deduced from it.
    Concrete geometry: later.
  - Later we could consider 2 types of lockers: cooled and normal. Normal ones
    could reduce costs on peltier and insulation, and also reduce vehicle weight
  - One MCU per module (no bay MCU). Each MCU has a hardcoded manufacturer
    serial number and model (A1, B2, ...) and announces itself on the CAN bus.
    CC assigns the module a colour; module lights its RGB LED accordingly.
    The serial-to-colour table is stored on the server, cached on CC.
    A module whose serial is not in the table gets a colour assigned by CC and
    the server is notified. Exact slot configuration does not need to be known.
    Colour is always paired with a blink pattern (colour-blind users, sunlight).
  - Electrical components per module: MCU + CAN transceiver, Peltier module
    (cooled modules only, with hot/cold side temperature sensors), air
    temperature sensor in the locker volume (used for the cold-ready gate and
    temperature logging), magnetic lock (short impulse to open, locks
    automatically on closing), unidirectional motor for closing (opening with a
    mechanical spring), door/latch sense switch actuated by the latch bolt
    ("closed" means "locked", verified when locking), signal RGB LED,
    13.56 MHz HF/NFC reader.
  - Heat rejection (prototype): Peltiers sit on the bottom of the locker and
    dump heat through an aluminium bottom plate. Later: a fan under every
    Peltier and ventilation holes in the bottom of the big hatch.
  - Condensation drain: to be designed in during construction.
  - Hot-swap connector, 7 pins: CAN_H, CAN_L, V+ x2, GND x2, PRESENT
    (shortest pin, breaks first). Pins are sized for the Peltier current.
  - Power gating: per-slot eFuse (hardware current limit) enabled by two chained
    74HC595 (16 outputs, one per slot) driven by 4 GPIO of CC (DATA, SRCLK,
    RCLK, OE with pull-up; SRCLR tied high). Outputs are high-impedance while
    CC resets, so modules stay powered by default. Enable also requires the
    PRESENT strap in hardware, so removing a module cuts power before the
    power pins separate. Since CC does not know the slot of a module, it finds
    the slot of a hung module by cutting slots one at a time.
  - Packages: pre-packed in a standard tote/sleeve with an HF/NFC tag at a
    fixed position, label printed by the pharmacy. The reader in the locker
    confirms that the right package is inside (and that it was taken out
    at handover). Reader per locker, one active at a time.
  - Loading modes: (a) pharmacist panel assigns a locker, (b) QR mode: the
    pharmacist shows the package QR to the camera and the matching locker opens.
    Handover: the customer shows the QR token to the camera (QR only, no code
    entry on the vehicle).
    Wrong-package and success feedback by blink pattern or tone, not by colour.
  - Access: only pharmacist, customer or technician can open a locker. Without
    CC the lockers stay locked (fail-secure). Mechanical key release for
    technicians on a dead module (proposed).
  - Firmware: bootloader in every module. Updated individually by service staff
    (service CAN connector inside the hatch), not over the air from CC.
  - On bus silence or CC outage: lockers stay locked, modules keep regulating
    their temperature autonomously, safety lights are driven by AR.
  - Big hatch, single door, for better protecting the modules from weather
    conditions like rain/snow/heat. Magnetic lock (impulse to open), a hinge
    opens it, a servo closes it. Hatch-closed state is reported (see HAT).
  - Cold modules are pre-cooled in place at the docking station (dock supply
    through the rover bus, not removed), then used in transit as a reserve
    (hot weather, etc.). Modes: PRECOOL (docked), HOLD (transit, hysteresis
    band), SAFE. A cold order is dispatched only when the module reports a
    stable temperature inside the band (cold-ready gate).
    Cooling vs. return-to-dock energy priority: TBD (SRS).
 
#### Pharmacy side
 
* Dock station: charges the rover (and supplies the bay bus for precooling,
  see BAY). Conductive contacts, not inductive (power level, alignment
  tolerance, efficiency).
  - Mechanical funnel absorbs several cm of lateral error.
  - Spring-loaded contacts with wiping action, corrosion-resistant plating, no
    pooling of water on the contacts.
  - Contacts are de-energized until the rover is detected; then a contactor
    with precharge closes. De-energized again on departure.
  - Located under a roof or in a small shelter (weather, ice).
  - Final approach driven by CC in guided mode, using a visual marker (AprilTag
    or ArUco) or an IR beacon on the dock. Docking is confirmed by charge
    current at the pack. (To verify: ArduRover has no native docking mode.)
  - Prototype: a sealed manual connector the pharmacist plugs in; the contact
    dock comes later.
* Packing, label printing and loading are handled by the pharmacist
  application (see Server side).
 
#### Server side
 
* It provides two user interfaces (pharmacist and technician), plus independent
  logics for observing vehicles, transmitting missions, commands, etc.
* Keeps the serial-to-colour table of modules, issues one-time QR/unlock tokens
  and records an audit trail of unlock attempts and state changes.
* MAVLink gateway that translates vehicle messages to domain events; business
  concepts (orders, codes, audit) stay on the server.
* Stores the reference paths from the survey run.
 
##### Service control panel
 
* Basically, a rich web browser client with a bunch of control elements.
* Main information sources are:
  - screen for video transmission from rover/uav onboarding camera
  - basic telemetry visualization
  - live map
  - bay overview: connected modules (serial, model, colour, health,
    temperature), "identify" blink for a module
 
##### Pharmacist control panel
 
* Less control elements compared to service
* Tasks like packing are managed through a separate application (Blazor):
  packing, label printing (colour and tag), locker assignment, QR loading mode
* "Call service" button
 
#### Deferred (decided, to be specified later)
 
* Authentication of individual locker MCUs
* Firmware image integrity/signing for module bootloaders
* Anti-theft features (tilt/lift detection, tamper alarm)
* Offline handover (QR token verification on CC without link)
* Hatch access and security model
* Mechanical key release for technicians (proposed)
* UAV (to be written in the SRS)
* Simulation and test setup
 
#### Open points (TBD)
 
* Lighting legal requirements; voice vs. buzzer
* CAN bus layout. One bus per row (or per-row isolation) is preferable: a hung
  module can hold a shared bus dominant, and cutting slot power does not fix it
* Cooling vs. return-to-dock priority; cold-chain classes first supported
* AR failsafe behaviour on CC loss or link loss; emergency stop
* Interlock: vehicle does not move unless hatch and all lockers are closed
* Charger on board vs. off board; power budget (Peltiers + drive + dock)
* Interface for CC path correction (setpoints vs. offset)
* Camera resolution sufficient for path correction
* Legal/regulatory review: Rx handover, GDPR (health data, video in public
  space), operation in public space
* .NET DroneCAN binding on CC (else a small local bridge service)
 
#### Analytical notes
 
* Decisions that fix the chassis (changing them later means rebuilding, not
  patching): GNSS/compass mast position, dock contact position, Peltier bottom
  plate and ventilation, lidar/ultrasonic/ranger placement.
* To verify against current documentation: ArduRover docking support, the
  MAVLink message and parameters for companion-computer obstacle distances, the
  access terms of the national NTRIP service, and the UART protocol of the lidar
  model you choose.
* My assumptions, correct if wrong: the hatch lock driver and closed-sense live
  on the hatch servo node; the air temperature sensor is inside each cooled
  locker (an ambient sensor on the vehicle is optional); the downward ranger
  uses I2C; the lidar uses UART.
* Largest remaining downstream risks: legality of unattended Rx handover and the
  offline-token behaviour. Both can change flows already specified here.
 