#### Simulation of the camera and the lidar

Goal: run the CC software (C, embedded Linux) unchanged against a simulated
world (Stride / RoverSim), for example to test sidewalk tracking in a closed
loop. Status (2026-12-17): the stand scripts and the camera bridge
(`sim/video_bridge.py`, Stride -> Hyper-V socket -> `/dev/video10`) exist and
work together with the Stride sender; the lidar bridge and the CC code are not
implemented.

##### Principle

The boundary is the Linux device, not a backend inside the C code. The C code
opens the same devices in simulation and on the rover, so the drivers are
exercised too. If GStreamer becomes the camera layer (see below), the camera
boundary is the pipeline source instead of `/dev/video`; lidar and CAN stay on
devices (pty, `vcan0`).

    Simulation:  Stride -> Hyper-V socket -> [bridge on Linux] -> /dev/videoN | /dev/ttyLIDAR -> CC (C)
    Real rover:  Camera / Lidar ------------------->  /dev/videoN | /dev/ttyLIDAR -> CC (C)

Moving to hardware replaces only the Stride/socket/bridge part with the real
sensors.

##### Bridge (small Linux daemon)

* Video: `sim/video_bridge.py` (Python first, an optimized C version later)
  listens on a Hyper-V socket (`AF_VSOCK` in the guest, module `hv_sock`, port
  5602), reads NV12 frames and writes them to `/dev/video10` (v4l2loopback) with
  the V4L2 streaming API (mmap, `VIDIOC_QBUF`), so the capture time of Stride
  goes into `buf.timestamp`. NV12 is what the TI ISP (`tiovxisp`) outputs on the
  BeagleY-AI, so the CC sees the same layout in simulation and on the board.
* Not tested yet: that v4l2loopback keeps a timestamp given in `QBUF`, and that
  the whole path works on the stand (TBD, first run on the VM).
* Lidar: receives points, writes them to a pty (e.g. created with `socat`)
  using the serial protocol of the lidar (RPLIDAR C1 class). Not part of this
  note yet.
* Other interfaces follow the same rule: AR = ArduPilot SITL Rover over a pty
  or UDP (MAVLink), CAN = `vcan0` with SocketCAN. Not part of this note.

##### Camera stream (Stride -> bridge)

The simulation runs on one machine, so there is no network protocol: a Hyper-V
socket is a plain byte stream from the Windows host to the VM. Stride connects
as a client (retries every second), the bridge listens. Service id for port N:
`0000NNNN-facb-11e6-bd58-64006a7986d3` (hex N; 5602 = `000015e2-...`, not yet
verified in the VM).

Frame record, little-endian (defined by `FrameHeader.cs` in RoverDeliverySim):

    magic u16 (0xCA4D) | fmt u8 (1 = NV12) | width u16 | height u16 |
    seq u32 | capture_us u64 | len u32 | len bytes of NV12

* Windows side: connecting to the VM needs elevation or membership in the local
  group `Hyper-V Administrators` (otherwise `WSAEACCES`, 10013); run Stride /
  Visual Studio as administrator, or add the user to the group and sign in again.
* 320x240, 15 fps by default. No JPEG, no fragmentation: the stream is reliable.
* `seq` lets the bridge detect lost frames (a restarted sender resets it).
* `capture_us` is the capture time on the MAVLink `time_boot` clock of the
  simulator (not the clock of the VM, not Windows wall time), so a slowed or
  paused simulation does not distort timing in the CC, and frames can be matched
  with MAVLink data. The bridge does not convert it.

##### Closed loop for sidewalk tracking

Stride camera frame -> bridge -> `/dev/videoN` -> CC computes lateral offset
and heading error -> MAVLink to AR (GUIDED; the CC never changes the AR mode)
-> SITL computes motors -> Stride moves the rover. Stride's ground truth
(true offset from the sidewalk edge) gives an automatic tracking error for
regression tests.

##### Not covered by the simulation (hardware bring-up only)

CSI timing, ISP behaviour, hardware H.264 encoder, CAN electrical behaviour
(terminators, TXD timeout), USB start-up behaviour of the real board, modem
power peaks, thermal effects.

##### Open points (TBD)

* Pixel format on the target board. Checked in the BeagleBoard docs ("Using
  IMX219 CSI Cameras", BeagleY-AI): the IMX219 sensor node reports
  `SRGGB8_1X8` (raw 8-bit Bayer) at 1920x1080 and `isp_required = yes`. So the
  camera device does not deliver YUV by itself: colour output needs the TI ISP
  pipeline (BeagleBoard's "Using Edge AI" page describes it: the TI Edge AI image
runs the IMX219 through the VPAC ISP with GStreamer `tiovx*` plugins; IMX219
only; not tested by us). The simulation sends NV12, the format `tiovxisp`
  outputs: per TI forum answers the supported outputs are GRAY8, GRAY16_LE, NV12
  and I420, not YUYV (the plugin wiki and source were not opened, TBD). Raw Bayer
  is not sent over the simulation stream (too heavy, and the later object
  detector needs colour). The CC input stage must be a setting (YUV from ISP vs
  raw Bayer + own demosaic). Only the documentation was read; the board was not
  tested.
  Same picture on other boards (web search results, not tested): i.MX8M Plus
  has its own ISP that converts raw Bayer to YUV, with a vendor userspace stack
  (NXP camera software pack, limited list of supported modules); Jetson Orin
  Nano gives raw RG10 over plain V4L2 and NV12 only via the Argus/ISP path
  (`nvarguscamerasrc`); Rockchip RK3588 uses RKISP with the vendor RkAiq
  library and per-sensor tuning. Common rule: a MIPI-CSI Bayer sensor means a
  vendor ISP stack, so the CC input stage must not assume plain YUV V4L2.
* Linux needs the `v4l2loopback` kernel module: a Hyper-V VM or a custom WSL
  kernel, not stock WSL2 (not needed if the camera goes through GStreamer
`appsink` instead of `/dev/video`). The stand distribution is Debian (see
below); the target distribution is not decided.
* Exact lidar protocol details and the point format of the Stride side.

##### Simulation stand (decision)

* Stand: minimal Debian x86-64 in a Hyper-V VM (4 GB RAM, 20 GB disk). It is a
  stand, not the target system: the CC code depends only on `/dev/*` (or the
  GStreamer source), so the distribution does not matter for it. It emulates a
  Raspberry Pi style environment (64-bit Linux without desktop, like Raspberry
  Pi OS Lite 64-bit; 32-bit rejected because all later platforms are 64-bit).
  The target image (probably Yocto, aarch64) is a separate topic; a Yocto build
  would run in WSL2 (inside its own ext4 disk), not now.
* Reproducibility: the VM image is not stored in the repo. The repo holds:
  - `sim/create-vm.ps1`: creates an empty Gen2 Hyper-V VM with the Debian
    installer ISO attached (elevated PowerShell).
  - `sim/provision.sh`: idempotent, installs the toolchain, `v4l2loopback`
    (`/dev/video10`), SocketCAN `vcan0` (systemd unit), `socat`, `ffmpeg`,
    `can-utils`.
* Steps: (1) `create-vm.ps1 -IsoPath <debian netinst iso>`, (2) install Debian
  minimal with an SSH server, (3) clone the repo in the VM, `sudo
  ./sim/provision.sh`, reboot, (4) check `/dev/video10` and `ip link show vcan0`.
* Status: scripts run on a real VM (2026-12-16): `/dev/video10`, `vcan0`, GStreamer
  work. The bridge was run in the VM as `python3 sim/video_bridge.py` (repo cloned
  to `~/PanteleimonDrive`); `hv_sock` was loaded in the VM already, but
  `provision.sh` does not load it yet (TBD). Step 2 is manual for now (a preseed file would remove it, later). The
  installer may pull in GNOME; purge it (`task-gnome-desktop`, `gdm3`) and set
  `systemctl set-default multi-user.target`.
* Stand access: the VM is on the internal switch `panteleimon-sim` (NAT), host
  192.168.77.1, VM 192.168.77.10, hostname `rover`, user `user`, password
  `panteleimon` (a throwaway test stand, the password is deliberately public).
  Secure Boot is off in the VM (unsigned DKMS module `v4l2loopback`).

##### Camera layer through GStreamer (proposed)

If GStreamer is the common camera layer, the simulation boundary moves from
`/dev/video` to the pipeline source, and the CC reads frames from an
`appsink` (GStreamer's C API is plain C). Only the pipeline string changes:

* simulation: a source that reads the Stride NV12 stream and feeds `appsink` (buffer PTS from `capture_us`); the form of this source is not decided (TBD)
* BeagleY-AI, TI Edge AI image: `v4l2src ! tiovxisp ! ... ! appsink`
* Raspberry Pi (reference only, not a target): `libcamerasrc ! ... ! appsink`
* USB camera: `v4l2src ! jpegdec ! appsink`

Not verified: that `tiovxisp` and `libcamerasrc` deliver frames to `appsink`
without trouble (check on hardware). The TI VPAC cmodel for PC emulation is a
restricted add-on (request and export control), so it is not part of the stand.

##### LTE link simulation (proposed)

The CC sees the modem as a network interface, so it is emulated at that level:
`tc netem`/`tbf` (delay, jitter, loss, bursts, bandwidth limit, outage), a real
WireGuard tunnel to a "server" container, failure scenarios (`ip link down/up`,
address change, modem reboot, NAT timeout). AT commands (signal, operator, SIM)
only if the CC needs them (a small AT responder on a pty). Not emulated:
modem power peaks, temperature, USB start-up problems of the real board.

##### Platform plan and what is emulated at each stage (decided)

1. Now: the stand emulates a Raspberry Pi style environment (x86-64 Debian VM
   built from `sim/` scripts, no VM image in the repo; camera source replaced
   in the GStreamer pipeline, bridge, `vcan0`, link simulation). No real
   Raspberry Pi hardware is bought (decision of the project owner).
2. BeagleY-AI with the TI Edge AI image and an IMX219 on CSI0 is bought. The
   board is real; only the hardware around it is emulated
   (hardware-in-the-loop): the PC runs Stride and sends camera frames over the network to
   the board (the stream format is not decided for this stage, TBD; the project
   owner notes a board with a real camera needs no stream at all), lidar data to a serial port, CAN through a
   USB-CAN adapter or a CAN emulator, and shapes the network link with
   `netem`. Caveats from the BeagleBoard documentation: the VPAC ISP is used in
   the Edge AI image (not in BeagleBoard Debian); IMX219 only; USB is reported
   unreliable at start-up (relevant for the LTE modem). Unverified: hardware
   H.264 in the Edge AI image, the package manager situation of that image, and
   frame delivery from `tiovxisp` to `appsink`.
3. Target platform: an industrial TI or NVIDIA computer (see
   `docs/components.md`, CC), chosen later.

The boards themselves cannot be emulated (no AM67A model in QEMU, an ARM64
image does not run in Hyper-V on x86); the stand reproduces only the
interfaces.
