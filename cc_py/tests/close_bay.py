"""Sends the close-hatch command (MAV_CMD_USER_1, param1 = close) and prints the ACK."""

import sys

from common import CODE_CLOSE_HATCH, run_bay_action

if __name__ == "__main__":
    sys.exit(run_bay_action(CODE_CLOSE_HATCH, __doc__))
