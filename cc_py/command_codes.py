"""Our commands to the vehicle: all go in COMMAND_LONG with MAV_CMD_USER_1, the code is in param1.

Codes are unique across the whole project (rover, bay, lockers, dock). The table is TBD, not final.
"""

MAV_CMD_USER_1 = 31010

CODE_OPEN_HATCH = 1
CODE_CLOSE_HATCH = 2
