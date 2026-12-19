"""Sends the open-hatch command (MAV_CMD_USER_1, param1 = open) and prints the ACK."""

import sys

from common import CODE_OPEN_HATCH, run_bay_action

if __name__ == "__main__":
    sys.exit(run_bay_action(CODE_OPEN_HATCH, __doc__))
