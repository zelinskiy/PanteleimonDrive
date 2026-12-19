"""Shared part of the manual command tests: send COMMAND_LONG, wait for COMMAND_ACK.

The code table is in ../command_codes.py. Default target: cc_commands.py in the VM.
"""

import argparse
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from command_codes import CODE_CLOSE_HATCH, CODE_OPEN_HATCH, MAV_CMD_USER_1  # noqa: E402, F401
from mavlink_connection import MavlinkConnection  # noqa: E402

MAV_RESULT_NAMES = {0: "ACCEPTED", 1: "TEMPORARILY_REJECTED", 2: "DENIED", 3: "UNSUPPORTED", 4: "FAILED",
                    5: "IN_PROGRESS", 6: "CANCELLED"}


def parse_args(description: str) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=description)
    ap.add_argument("--mavlink-out", default="udpout:192.168.77.10:14580")
    ap.add_argument("--mavlink-in", default=None, help="optional fixed local address, e.g. udpin:0.0.0.0:14581 (Linux only)")
    ap.add_argument("--timeout", type=float, default=2.0, help="wait for ACK per attempt (s)")
    ap.add_argument("--retries", type=int, default=3)
    return ap.parse_args()


def send_command(link: MavlinkConnection, command: int, action: int, timeout_s: float, retries: int) -> int:
    """Returns the MAV_RESULT of the ACK, or -1 when no ACK came. The confirmation field counts the attempts (0, 1, ...)."""
    for attempt in range(retries):
        link.mav.mav.command_long_send(
            link.target_system, link.target_component, command, attempt,
            action, 0, 0, 0, 0, 0, 0)
        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            msg = link.mav.recv_match(type="COMMAND_ACK", blocking=True, timeout=0.1)
            if msg is not None and msg.command == command:
                return msg.result
    return -1


def run_bay_action(action: int, description: str) -> int:
    args = parse_args(description)
    link = MavlinkConnection(args.mavlink_out, args.mavlink_in)
    try:
        result = send_command(link, command=MAV_CMD_USER_1, action=action,
                              timeout_s=args.timeout, retries=args.retries)
    finally:
        link.close()
    if result < 0:
        print("no ACK")
        return 1
    print(f"ACK: {MAV_RESULT_NAMES.get(result, result)}")
    return 0 if result == 0 else 1
