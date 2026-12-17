# cc_py: CC vision stub (Python)

Stub of the CC vision and control chain: find a red blob in the camera frame
and drive towards it (MAVLink to AR). Python first, C later.

    v4l2_capture.py  Frame        vision_ball.py  Observation   control.py  Command   mavlink_out.py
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

Look at the sent messages with e.g. `mavproxy.py --master=udpin:127.0.0.1:14550`.

## Status / TBD

* Not run on the VM yet (written on Windows; detector and controller checked on synthetic frames only).
* Red thresholds (`--v-min`, `--u-max`) are guesses, to tune on the Stride scene.
* Whether v4l2loopback keeps the Stride timestamp: the log prints `t=` per frame, check it.
* Stride does not yet handle `SET_POSITION_TARGET_LOCAL_NED`.
