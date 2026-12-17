"""Control synthesis. Interface of any controller: `step(Observation) -> Command`.

Stub behaviour: turn towards the target, drive forward slower when the target is
off to the side, stop when the target is lost or close (large on the frame).
"""

from types_ import Command, Observation


def _clamp(value: float, limit: float) -> float:
    return max(-limit, min(limit, value))


class GoToTargetController:
    def __init__(self, max_forward_mps: float = 0.5, yaw_gain_rps: float = 0.8,
                 max_yaw_rps: float = 1.0, stop_size: float = 0.15) -> None:
        self.max_forward_mps = max_forward_mps
        self.yaw_gain_rps = yaw_gain_rps    # yaw rate at bearing = 1
        self.max_yaw_rps = max_yaw_rps
        self.stop_size = stop_size          # target covers this share of the chroma plane: arrived

    def step(self, obs: Observation) -> Command:
        if not obs.found or obs.size >= self.stop_size:
            return Command(0.0, 0.0, obs.timestamp_us)
        yaw = _clamp(self.yaw_gain_rps * obs.bearing, self.max_yaw_rps)
        forward = self.max_forward_mps * (1.0 - min(abs(obs.bearing), 1.0))
        return Command(forward, yaw, obs.timestamp_us)
