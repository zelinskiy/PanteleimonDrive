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

* Sides: Server, Pharmacy, Dock, Vehicle, UAV (described below)

#### Vehicle side
* Components:
  - CC:  Embedded Linux companion computer (SoC/SBC with CAN interface).
    Runs the vehicle adapter, video encoding/streaming, CV (QR codes), LTE/VPN,
    MAVLink forwarding, DroneCAN master for the BAY and the colour/identity
    logic of the lockers. Soft real-time only.
    Prototype: BeagleY-AI (TI AM67A: CAN-FD controllers, hardware H.264
    encoder, MIPI-CSI); external CAN transceiver needed. Production candidate:
    i.MX8M Plus SoM (industrial temperature range). Raspberry Pi excluded
    (price).
  - AR:  ArduRover prebuilt controller. Owns driving, odometry, failsafe and
    the safety lights (see LGT). Not connected to the BAY buses. Also acts as
    watchdog for CC: resets CC when its heartbeat stops (mechanism TBD, e.g.
    a script or a reset line driven by an AR output).
  - LTE: LTE/GNSS modem (4G for prototype, later 5G)
  - GPS: GNSS module, mandatory (geofence and safe-return checks need
    position; LTE positioning is not sufficient). RTK or vision/odometry
    fallback for urban canyons: TBD
  - CAM: Frontal camera (QVGA or VGA) -- face detection will be an overkill,
    but reads QR codes (loading and handover mode, see BAY)
  - GMB: Camera gimbal (fitted, reduces dead angles), driven by AR mount
    outputs
  - LDR: Cheap 2D spinning lidar, front-mounted, on CC via UART. CC processes
    it and feeds obstacle distances to AR (MAVLink).
  - RNG: Cheap downward-facing ranger (curbs, drop-offs) on CC via I2C; CC
    reports to AR.
  - USS: 4 front ultrasonic sensors directly on AR (stop path works without
    CC). I2C, one AR I2C port, a distinct address per sensor. Not the cheapest
    Arduino-class modules.
  - DRV: 6 wheels, able to climb small curbs. Skid steer (turns in place in
    narrow spaces): 6 motors, 3 per side, driven by AR (ThrottleLeft/Right).
    Wheel encoders on the middle wheels, read by AR (odometry). Chassis and
    mount details in a separate discussion.
  - BAT: 4S LiFePO4 pack (12.8 V nominal, 10-14.6 V), integrated BMS that
    blocks charging below 0 degC. Main fuse (rating TBD, after the power
    budget). Battery compartment heater: silicone heater pad fed from the bus
    (runs from the dock supply when docked), switched by the body node (BDY)
    from an NTC on the pack, with a bimetal thermal cutoff as hardware
    backstop. Waste heat cannot be used, and the locker Peltiers cannot be
    counted on for this.
  - BAY: Array of modular lockers (separate component, up to 16 lockers)
  - HAT: Big hatch. Servo closes it (current telemetry for stall detection);
    magnetic impulse lock, opto-isolated driver as on the locker module
    (opto, low-side MOSFET, flyback diode, gate pull-down, gate zener clamp);
    hatch-closed sensor = reed switch with magnet, one input with pull-up and
    RC debounce. All on the body node (BDY).
  - BDY: Body node, a DroneCAN node with its own MCU on the CC bus (was the
    hatch servo node). Hatch servo, hatch lock driver and closed sensor, lock
    heater against icing, battery compartment heater, projector enable.
  - LGT: Signal lights and forward projector light. Safety lights (headlight,
    hazard) on AR outputs, so they work without CC (relay/servo outputs,
    NeoPixel/ProfiLED strings, Lua scripting; turn-signal logic needs a script,
    to be verified). Comfort/status patterns (e.g. "arrived") from CC.
    Projector: constant-current driver with thermal cutoff (NTC on the LED),
    no visible PWM flicker for the camera. Not a safety light: enabled by the
    body node (BDY) on request from CC. Legal requirements for lighting: TBD.
  - SPK: Speaker for signalling -- do we need voice/music or just a buzzer?
    (TBD). Also used for non-colour feedback (e.g. wrong package).
  - ESTOP: No separate hardware e-stop chain. Rely on the Pixhawk as far as
    possible: safety switch (on the GNSS mast unit, GPS1 port), disarm,
    failsafe and the motor emergency stop; remote stop over MAVLink. Lockers
    lock themselves (fail-secure); the rest is software. A manual service
    disconnect with the main fuse cuts everything.
  - KPD: Optional weather-protected keypad with LCD (sunlight-readable) as a
    DroneCAN node with its own MCU on the CC bus (no new bus). For entering the
    one-time code without a smartphone. Attempt limiting and lockout are
    enforced by CC and server. IP rating and bus choice: TBD.
* Communication:
  - Server <-> vehicle: MAVLink 2 with a custom dialect over the LTE tunnel
    (VPN). Commands carry a command ID with explicit ACK/NACK and retries;
    heartbeat gives link-loss detection. The server-side gateway translates to
    domain events. Video is a separate stream (protocol TBD).
  - CC <-> AR: MAVLink over UART.
  - CC <-> BAY: DroneCAN (dynamic node ID allocation by CC, node info with
    model and serial). One bus for both rows and the body node, 120 ohm
    terminations at both ends of the bay backplane, none on the modules.
    Fault handling: a stuck module is cut by its slot eFuse, and the module
    transceiver has a TXD dominant timeout (see BAY). A CAN TVS on every slot
    of the backplane. A per-slot CAN disconnect (relay or fault-protected
    switch) only as a footprint, not fitted.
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
  - Electrical components per module: MCU + CAN transceiver (3.3 V, with TXD
    dominant timeout, TI TCAN33x class, replaces the SN65HVD230), Peltier module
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
    Handover: customer shows a QR token, enters the one-time code (keypad,
    if fitted), or calls the support line with a generated one-time code
    (e.g. a phone link with the code as postfix, "...#123"); the server
    validates the code and opens the locker. Audio prompts, if any, run on the
    server (IVR), never on the CC. All paths use the same checks (CC
    confirmation, rover at destination, token validity).
    Wrong-package and success feedback by blink pattern or tone, not by colour.
  - Access: only pharmacist, customer or technician can open a locker. A locker
    never opens without confirmation from CC. Without CC the lockers stay
    locked (fail-secure). Mechanical key release for technicians on a dead
    module (proposed).
  - Module loss: presence is monitored by DroneCAN heartbeats only (no
    separate presence readback). A missing heartbeat during a mission
    raises a mandatory alarm (possible module removal), recorded on the server.
  - Firmware: bootloader in every module. Updated individually by service staff
    (service CAN connector inside the hatch), not over the air from CC.
  - On bus silence or CC outage: lockers stay locked, modules keep regulating
    their temperature autonomously, safety lights are driven by AR.
  - Big hatch single door for better protecting the modules from
    weather conditions like rain/snow/heat. Anti-vandal measures only on the
    outer perimeter (hatch); a legally opened hatch is logged with the
    authenticated user. One heater for the outer lock against icing; inner
    locks have none. Condensation in cooled modules: drain holes like in a
    freezer (prototype), electronics kept out of the drain path.
    Sensitive electronics are heat-insulated; summer overheating is not
    otherwise handled in the prototype (module hot-side over-temperature
    cutoff stays).
  - Cold modules are pre-cooled in place at the docking station (dock supply
    through the rover bus, not removed), then used in transit as a reserve
    (hot weather, etc.). Modes: PRECOOL (docked), HOLD (transit, hysteresis
    band), SAFE. A cold order is dispatched only when the module reports a
    stable temperature inside the band (cold-ready gate).
    Cooling vs. return-to-dock energy priority: TBD (SRS).
    Cooling only for now. Reversing the Peltier current (H-bridge) would
    allow heating against freezing of the product in cold weather; deferred.
    Until then a lower temperature limit stops cooling.

#### Range and power

* The power budget is counted later, when the hardware is set up. Agile but
  realistic for now.
* Known limitation, to be shown to the user: a full set of 16 modules,
  especially cooled ones in hot weather, reduces the operational range
  drastically.
* Stand tests later: consumption by configuration (number and type of modules,
  cooling), weather conditions (ambient temperature, ...), payload and route.
* Server side: a simple range calculator depending on configuration, weather
  and battery state, used by the planner (window offering and the safe-return
  energy check). Conservative default margins until measured. Modules report
  their power draw to validate the calculator.

#### Dock side

* Dock: installed and operated by the operating company. Belongs to an Area, has
  a position and capacity, may be linked to a Pharmacy.
* Components (prototype choices TBD):
  - DCH: charging pad (contacts or inductive: TBD) with current sensing.
    Assumed for the vehicle schematic until the dock is designed: conductive
    contacts, charger in the dock (off board), the rover receives the charge
    voltage (<= 15 V, inside the locker supply window). On the rover the dock
    input feeds the BMS charge input and, through an ideal diode, the bay bus
    (pre-cooling without cycling the battery). Bulk capacitance on the bus
    depends on the dock.
    The pharmacist can fix simple problems, e.g. a disconnected pad.
  - DAL: alignment aids (guide rails/funnel, fiducial or QR marker for the
    frontal camera) and docked detection (charging contact sensed by AR/CC).
  - DPW: supply for charging and in-place pre-cooling of cooled modules at the
    same time (capacity TBD, see Range and power).
  - DHT: heat rejection path for pre-cooling (air path, fans).
  - DLK: link to the server (LTE, Wi-Fi or wired: TBD), reports occupancy,
    charging and pre-cooling state for scheduling.
  - Loading position with a weather cover for the pharmacist.
* Dock states: free, occupied, charging, pre-cooling.

#### Server side

* It provides two user interfaces (pharmacist and technician), plus independent
  logics for observing vehicles, transmitting missions, commands, etc.
* Keeps the serial-to-colour table of modules, issues one-time QR/unlock tokens
  and records an audit trail of unlock attempts and state changes.
* MAVLink gateway that translates vehicle messages to domain events; business
  concepts (orders, codes, audit) stay on the server.
* Telephony gateway for the support line (code-based unlock, accessibility).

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

#### Principles and known limitations

* Build first, optimize next: cost, weight and power are not optimized in the
  prototype.
* Accessibility: locker height cannot be adjusted. Help comes from assistants
  and the support-line unlock path.
* Range drops drastically with 16 modules in hot weather (see Range and power).
* Cooling only; no heating of the product in cold weather and no special
  summer protection in the prototype. (The battery compartment and the outer
  lock are heated, see BAT and HAT.)

#### Open points (TBD)

* Lighting legal requirements (later); voice vs. buzzer
* Cooling vs. return-to-dock priority; cold-chain classes first supported
* Mechanical override key (proposed, not confirmed)
* UAV, to be written in the SRS
* .NET DroneCAN binding on CC (else a small local bridge service)
* Power budget and dock supply capacity (after stand tests); main fuse rating
* Winter operation (Peltier heating) and summer thermal limits
* RTK or fallback positioning; dock charging type and alignment (vehicle
  schematic assumes contacts with an off-board charger)
* Chassis, wheel mount and suspension for 6 wheels (separate discussion)