# cc_py: CC vision stub (Python)

Stub of the CC vision and control chain: find a red blob in the camera frame
and drive towards it (MAVLink to AR). Python first, C later.

    v4l2_capture.py  Frame        vision_ball.py  Observation   control.py  Command   mavlink_connection.py
    /dev/video10 --------------> detector ------------------> controller ----------> MAVLink -> AR
                       (stage 2)         (stage 3)                 (stage 4)           (stage 5)
    cc_vision.py = stage 1 (main, the only file that knows which implementations are used)

The stages exchange only the records in `types_.py`. To replace a stage, write a
class with the same method: `read(timeout)`, `process(Frame)`, `step(Observation)`,
`send(Command)`.

## Run (in the simulation VM, bridge and Stride already running)

    cd ~/PanteleimonDrive/cc_py
    python3 -m venv --system-site-packages .venv && . .venv/bin/activate
    pip install -r requirements.txt
    python3 cc_vision.py --no-send                      # only log what it sees
    python3 cc_vision.py --mavlink-out udpout:192.168.77.1:14570 --mavlink-in udpin:0.0.0.0:14571

* `--mavlink-out`: where commands go (default `udpout:192.168.77.1:14570`, Stride on the host).
* `--mavlink-in`: our own fixed local address (default `udpin:0.0.0.0:14571`). Stride accepts
  packets only from the remote address it is configured with, so the CC binds this port
  and sends from it. Only the `udpin` + `udpout` pair is supported for now.
* MAVLink 2 only: `mavlink_connection.py` sets `MAVLINK20=1` before importing pymavlink,
  because Stride (asv-mavlink) parses MAVLink 2 only. Keep it if you write another link.

Host side (Windows): the frame stream into the VM is a Hyper-V socket, so Stride / Visual Studio
must run as administrator or the user must be in the local group `Hyper-V Administrators`
(otherwise `WSAEACCES`, 10013); see `../docs/simulation.md`.

## Status / TBD

* The CC and Stride chain works on the VM: frames in, `SET_POSITION_TARGET_LOCAL_NED` out, handled by Stride.
* v4l2loopback keeps the Stride frame time (checked); about 14.9 fps at the 15 fps default.
* Red thresholds (`--v-min`, `--u-max`) are guesses, to tune on the Stride scene.
* Telemetry from AR is not received or parsed yet (TBD).
