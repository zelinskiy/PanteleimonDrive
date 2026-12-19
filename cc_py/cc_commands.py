"""CC command process: MAVLink COMMAND_LONG (MAV_CMD_USER_1) -> CAN frame to the body node -> COMMAND_ACK.

ACCEPTED means "the CAN frame was sent": the bay firmware does not answer yet (TBD).
CAN ids and payloads match firmware/bay (placeholders there too).

    python3 cc_commands.py --mavlink-in udpin:0.0.0.0:14580 --can vcan0
"""

import argparse
import os
import time

os.environ.setdefault("MAVLINK20", "1")

from pymavlink import mavutil  # noqa: E402

from can_bus import CanBus  # noqa: E402
from command_codes import CODE_CLOSE_HATCH, CODE_OPEN_HATCH, MAV_CMD_USER_1  # noqa: E402

CAN_ID_HATCH_COMMAND = 0x110
HEARTBEAT_PERIOD_S = 1.0

CAN_FRAMES = {
    CODE_OPEN_HATCH: (CAN_ID_HATCH_COMMAND, bytes([1])),
    CODE_CLOSE_HATCH: (CAN_ID_HATCH_COMMAND, bytes([0])),
}


def handle(mav, can: CanBus, msg) -> None:
    if msg.command != MAV_CMD_USER_1:
        return
    code = int(msg.param1)
    frame = CAN_FRAMES.get(code)
    if frame is None:
        result = mavutil.mavlink.MAV_RESULT_UNSUPPORTED
    else:
        can_id, data = frame
        can.send(can_id, data)
        result = mavutil.mavlink.MAV_RESULT_ACCEPTED
    print(f"code {code} from ({msg.get_srcSystem()},{msg.get_srcComponent()}) -> result {result}", flush=True)
    mav.mav.command_ack_send(MAV_CMD_USER_1, result, 0, 0, msg.get_srcSystem(), msg.get_srcComponent())


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--mavlink-in", default="udpin:0.0.0.0:14580")
    ap.add_argument("--can", default="vcan0")
    ap.add_argument("--system-id", type=int, default=1)
    ap.add_argument("--component-id", type=int, default=191)
    args = ap.parse_args()

    mav = mavutil.mavlink_connection(args.mavlink_in, source_system=args.system_id,
                                     source_component=args.component_id)
    can = CanBus(args.can)
    print(f"listening {args.mavlink_in}, CAN {args.can}", flush=True)
    last_heartbeat = 0.0
    try:
        while True:
            msg = mav.recv_match(type="COMMAND_LONG", blocking=True, timeout=0.2)
            if msg is not None:
                handle(mav, can, msg)
            now = time.monotonic()
            if now - last_heartbeat >= HEARTBEAT_PERIOD_S and mav.last_address:
                last_heartbeat = now
                mav.mav.heartbeat_send(mavutil.mavlink.MAV_TYPE_ONBOARD_CONTROLLER,
                                       mavutil.mavlink.MAV_AUTOPILOT_INVALID, 0, 0,
                                       mavutil.mavlink.MAV_STATE_ACTIVE)
    except KeyboardInterrupt:
        pass
    finally:
        can.close()
        mav.close()


if __name__ == "__main__":
    main()
