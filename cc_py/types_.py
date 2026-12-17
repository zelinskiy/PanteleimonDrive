"""Data passed between the modules. No logic here.

Each stage knows only these records, not the other stages:

    capture -> Frame -> vision -> Observation -> control -> Command -> link

Replacing a stage (another detector, another controller, another link) means
writing a class with the same method and nothing else changes.
"""

from dataclasses import dataclass


@dataclass(frozen=True)
class Frame:
    """One NV12 camera frame (Y plane, then interleaved U/V at half resolution)."""
    width: int
    height: int
    data: bytes          # width*height*3/2 bytes
    seq: int             # counter of frames read by this process
    timestamp_us: int    # capture time from the V4L2 buffer (simulator time_boot clock)


@dataclass(frozen=True)
class Observation:
    """What the vision stage found"""
    found: bool
    bearing: float = 0.0   # -1 (left edge) .. +1 (right edge), 0 = straight ahead
    size: float = 0.0      # share of the frame covered by the target, 0..1 (proxy for distance)
    timestamp_us: int = 0  # copied from the Frame


@dataclass(frozen=True)
class Command:
    """What the rover should do now, in body axes."""
    forward_mps: float = 0.0    # + forward
    yaw_rate_rps: float = 0.0   # + clockwise seen from above (turn right)
    timestamp_us: int = 0       # copied from the Observation
