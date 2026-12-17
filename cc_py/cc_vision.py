#!/usr/bin/env python3
"""Stage 1: main program. Wires capture -> vision -> control -> link and logs one line per frame.

Only this file knows which implementation is used for each stage; the stages
know nothing about each other (see types_.py). Stub task: find a red blob and
drive towards it.

Example (in the simulation VM):
    python3 cc_vision.py --device /dev/video10 --mavlink-out udpout:192.168.77.1:14570 --mavlink-in udpin:0.0.0.0:14571
"""

import argparse
import signal
import sys
import time

from control import GoToTargetController
from mavlink_connection import MavlinkConnection
from types_ import Command
from v4l2_capture import V4l2Capture
from vision_ball import RedBlobDetector


def open_capture(device: str) -> V4l2Capture:
    """The loopback device has no format until the bridge gets the first frame: wait for it."""
    while True:
        try:
            return V4l2Capture(device)
        except OSError as error:
            print(f"waiting for {device}: {error}", flush=True)
            time.sleep(1.0)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--device", default="/dev/video10", help="V4L2 capture device")
    ap.add_argument("--mavlink-out", default="udpout:192.168.77.1:14570",
                    help="where to send MAVLink, pymavlink connection string (simulation: Stride on the host)")
    ap.add_argument("--mavlink-in", default="udpin:0.0.0.0:14571",
                    help="our own address: packets go out from it and replies come to it; empty = any port")
    ap.add_argument("--no-send", action="store_true", help="do not open the MAVLink link, only log")
    ap.add_argument("--frame-timeout", type=float, default=0.5, help="no frame for this long: command stop (s)")
    ap.add_argument("--v-min", type=int, default=170, help="red: minimal V (0..255)")
    ap.add_argument("--u-max", type=int, default=130, help="red: maximal U (0..255)")
    ap.add_argument("--min-size", type=float, default=0.001, help="smallest target, share of the frame")
    ap.add_argument("--stop-size", type=float, default=0.15, help="target this big = arrived, stop")
    ap.add_argument("--max-forward", type=float, default=0.5, help="forward speed limit, m/s")
    ap.add_argument("--yaw-gain", type=float, default=0.8, help="yaw rate at the frame edge, rad/s")
    ap.add_argument("--max-yaw", type=float, default=1.0, help="yaw rate limit, rad/s")
    args = ap.parse_args()

    capture = open_capture(args.device)
    vision = RedBlobDetector(args.v_min, args.u_max, args.min_size)
    controller = GoToTargetController(args.max_forward, args.yaw_gain, args.max_yaw, args.stop_size)
    link = None if args.no_send else MavlinkConnection(args.mavlink_out, args.mavlink_in)

    running = True

    def stop(*_):
        nonlocal running
        running = False

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    print(f"capture {args.device}: NV12 {capture.width}x{capture.height}", flush=True)

    try:
        while running:
            frame = capture.read(args.frame_timeout)
            if frame is None:
                print("no frame -> stop", flush=True)
                command = Command()
            else:
                obs = vision.process(frame)
                command = controller.step(obs)
                print(f"seq={frame.seq} t={frame.timestamp_us}us found={int(obs.found)} "
                      f"bearing={obs.bearing:+.2f} size={obs.size:.4f} "
                      f"-> fwd={command.forward_mps:.2f} yaw={command.yaw_rate_rps:+.2f}", flush=True)
            if link is not None:
                link.send(command)
    finally:
        if link is not None:
            link.send(Command())   # last word: stop
            link.close()
        capture.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
