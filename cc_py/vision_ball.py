"""Stub: find a red blob in an NV12 frame.

Interface of any detector: `process(Frame) -> Observation`. The shape of the
target does not matter, it is just "the area of red pixels". Red is detected in
the chroma plane: V (red difference) high and U (blue difference) not high.
Thresholds are TBD and tuned against the Stride scene.
"""

import numpy as np

from types_ import Frame, Observation


class RedBlobDetector:
    def __init__(self, v_min: int = 170, u_max: int = 130, min_size: float = 0.001) -> None:
        self.v_min = v_min
        self.u_max = u_max
        self.min_size = min_size   # share of the chroma plane below which we say "not found"

    def process(self, frame: Frame) -> Observation:
        w, h = frame.width, frame.height
        uv = np.frombuffer(frame.data, dtype=np.uint8, count=w * h // 2, offset=w * h).reshape(h // 2, w // 2, 2)
        mask = (uv[:, :, 1] >= self.v_min) & (uv[:, :, 0] <= self.u_max)
        count = int(mask.sum())
        size = count / mask.size
        if size < self.min_size:
            return Observation(found=False, timestamp_us=frame.timestamp_us)
        columns = np.nonzero(mask)[1]
        centre = (float(columns.mean()) + 0.5) / mask.shape[1]   # 0..1
        return Observation(found=True, bearing=2.0 * centre - 1.0, size=size, timestamp_us=frame.timestamp_us)
