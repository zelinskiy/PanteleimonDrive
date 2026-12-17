"""Stage 5: MAVLink connection to the autopilot (AR). Packs a Command and sends it.

Interface of any link: `send(Command)` and `close()`. The rest of the program
does not know about MAVLink. The connection is bidirectional at the socket level
(our own address is fixed, replies from AR come back to it), but nothing is
received or parsed yet: telemetry from AR is a later step (TBD).

Message: SET_POSITION_TARGET_LOCAL_NED, frame BODY_OFFSET_NED (x forward, y right),
only vx and yaw_rate are used. ArduRover accepts it in GUIDED and stops by itself
when the messages stop (GUID_TIMEOUT). The CC never changes the AR mode.
"""

import os
import time

# Must be set before pymavlink is imported; Stride (asv-mavlink) parses MAVLink 2 only
os.environ.setdefault("MAVLINK20", "1")

from pymavlink import mavutil  # noqa: E402

from types_ import Command

FRAME_BODY_OFFSET_NED = 9
# Ignore: x y z (1|2|4), vy vz (16|32), ax ay az (64|128|256), yaw (1024). Used: vx (8), yaw_rate (2048).
TYPE_MASK_VX_YAWRATE = 1 | 2 | 4 | 16 | 32 | 64 | 128 | 256 | 1024
HEARTBEAT_PERIOD_S = 1.0


class MavlinkConnection:
    def __init__(self, out_endpoint: str, in_endpoint: str | None = None, system_id: int = 1,
                 component_id: int = 191, target_system: int = 1, target_component: int = 1) -> None:
        self.mav = mavutil.mavlink_connection(out_endpoint, source_system=system_id, source_component=component_id)
        if in_endpoint:
            self._bind(out_endpoint, in_endpoint)
        self.target_system = target_system
        self.target_component = target_component
        self._last_heartbeat = 0.0

    def _bind(self, out_endpoint: str, in_endpoint: str) -> None:
        """Fixes our own address: asv-mavlink (Stride) accepts packets only from the remote address it is configured with."""
        kind, _, address = in_endpoint.partition(":")
        if kind != "udpin" or not out_endpoint.startswith("udpout:"):
            raise ValueError(f"unsupported pair: in={in_endpoint} out={out_endpoint} (only udpin + udpout for now)")
        host, _, port = address.rpartition(":")
        self.mav.port.bind((host or "0.0.0.0", int(port)))

    def send(self, command: Command) -> None:
        self._heartbeat_if_due()
        self.mav.mav.set_position_target_local_ned_send(
            command.timestamp_us // 1000 & 0xFFFFFFFF,
            self.target_system, self.target_component, FRAME_BODY_OFFSET_NED, TYPE_MASK_VX_YAWRATE,
            0, 0, 0,
            command.forward_mps, 0, 0,
            0, 0, 0,
            0, command.yaw_rate_rps)

    def _heartbeat_if_due(self) -> None:
        now = time.monotonic()
        if now - self._last_heartbeat < HEARTBEAT_PERIOD_S:
            return
        self._last_heartbeat = now
        self.mav.mav.heartbeat_send(mavutil.mavlink.MAV_TYPE_ONBOARD_CONTROLLER,
                                    mavutil.mavlink.MAV_AUTOPILOT_INVALID, 0, 0, mavutil.mavlink.MAV_STATE_ACTIVE)

    def close(self) -> None:
        self.mav.close()
