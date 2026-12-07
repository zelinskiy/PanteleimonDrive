#### Components overview

* Actors:
  - Pharmacist User, packing and loading rovers, small fixes (e.g. charging pad disconnect)
  - Customer (patient or registered caregiver), receives the package
  - Control Panel User (aka service guy) for setup, problem solving and
    module maintenance (firmware, replacement)
  - Server for scheduling and making small decisions
  - Rover Vehicle, working horse for delivery
  - UAV drone for problem solving assistance (e.g. when vehicle camera is down)
    -- to be specified later in the SRS

* Sides: Server, Pharmacy, Vehicle, UAV (described below)

#### Vehicle side
* Components:
  - CC:  Embedded Linux companion computer (SoC/SBC with CAN interface).
    Runs the vehicle adapter, video encoding/streaming, CV (QR codes), LTE/VPN,
    MAVLink forwarding, DroneCAN master for the BAY and the colour/identity
    logic of the lockers. Soft real-time only.
  - AR:  ArduRover prebuilt controller. Owns driving, odometry, failsafe and
    the safety lights (see LGT). Not connected to the BAY buses.
  - LTE: LTE/GNSS modem (4G for prototype, later 5G)
  - GPS: Optional GPS module (LTE could be overwhelmed)
  - CAM: Frontal camera (QVGA or VGA) -- face detection will be an overkill,
    but reads QR codes (loading and handover mode, see BAY)
  - GMB: Optional camera gimbal (will allow to reduce dead angles)
  - BAY: Array of modular lockers (separate component, up to 16 lockers)
  - HAT: Big hatch servo on a DroneCAN servo node (current telemetry for stall
    detection)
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
  - Security: standard measures are sufficient for now (Linux, LTE/VPN tunnel).
    No per-locker asymmetric crypto. Trust boundary = vehicle interior + tunnel.
    Unlock/QR tokens are issued by the server (one-time, short expiry).
* BAY: Modular locker component
  - Hot swapping
  - Consist of 2 rows, each 8 lockers max.
  - Locker sizes: A1=1x1, A=2x1, A4=4x1, A8=8x1, B2=2x2, B4=4x2, B8=8x2
  - Later we could consider 2 types of lockers: cooled and normal. Normal ones
    could reduce costs on peltier and insulation, and also reduce vehicle weight
  - One MCU per module (no bay MCU). Each MCU has a hardcoded manufacturer
    serial number and model (A1, B2, ...) and announces itself on the CAN bus.
    CC assigns the module a colour; module lights its RGB LED accordingly.
    The serial-to-colour table is stored on the server, cached on CC.
    Exact slot configuration does not need to be known. Colour is always
    paired with a blink pattern (colour-blind users, sunlight).
  - Electrical components per module: MCU + CAN transceiver, Peltier module
    (cooled modules only, with hot/cold side temperature sensors), magnetic lock
    (short impulse to open, locks automatically on closing), unidirectional
    motor for closing (opening with a mechanical spring), door/latch sense
    switch actuated by the latch bolt ("closed" means "locked", verified when
    locking), signal RGB LED, 13.56 MHz HF/NFC reader.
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
    Handover: customer shows a QR token or enters the one-time code.
    Wrong-package and success feedback by blink pattern or tone, not by colour.
  - Access: only pharmacist, customer or technician can open a locker. Without
    CC the lockers stay locked (fail-secure). Mechanical key release for
    technicians on a dead module (proposed).
  - Firmware: bootloader in every module. Updated individually by service staff
    (service CAN connector inside the hatch), not over the air from CC.
  - On bus silence or CC outage: lockers stay locked, modules keep regulating
    their temperature autonomously, safety lights are driven by AR.
  - Big hatch single door for better protecting the modules from
    weather conditions like rain/snow/heat.
  - Cold modules are pre-cooled in place at the docking station (dock supply
    through the rover bus, not removed), then used in transit as a reserve
    (hot weather, etc.). Modes: PRECOOL (docked), HOLD (transit, hysteresis
    band), SAFE. A cold order is dispatched only when the module reports a
    stable temperature inside the band (cold-ready gate).
    Cooling vs. return-to-dock energy priority: TBD (SRS).

#### Server side

* It provides two user interfaces (pharmacist and technician), plus independent
  logics for observing vehicles, transmitting missions, commands, etc.
* Keeps the serial-to-colour table of modules, issues one-time QR/unlock tokens
  and records an audit trail of unlock attempts and state changes.
* MAVLink gateway that translates vehicle messages to domain events; business
  concepts (orders, codes, audit) stay on the server.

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
* Tasks like packing are managed through a separate application (blazor):
  packing, label printing (colour and tag), locker assignment, QR loading mode
* "Call service" button

#### Open points (TBD)

* Lighting legal requirements; voice vs. buzzer
* CAN bus layout (one bus per row or one for both)
* Cooling vs. return-to-dock priority; cold-chain classes first supported
* Mechanical override key (proposed, not confirmed)
* UAV, to be written in the SRS
* .NET DroneCAN binding on CC (else a small local bridge service)