#!/usr/bin/env python3
"""Receive the RoverSim camera stream (raw NV12 over UDP chunks) and print per-frame delay.

The sender (Stride) and this script run on different clocks, so absolute latency
cannot be measured. The reported delay is relative: for each frame,

    raw = arrival time of its last chunk - capture time written by the sender
    delay = raw - min(raw over the last --window seconds)

so it shows how much slower than the best recent frame each frame was (conversion,
queueing and network jitter). Only the Python standard library is needed.

Chunk layout (little-endian), see FrameHeader.cs in RoverDeliverySim:
    magic u16 | fmt u8 | width u16 | height u16 | seq u32 | capture_us u64 | len u32 | offset u32 | data
"""

import argparse
import socket
import struct
import time
from collections import deque
from dataclasses import dataclass, field

HEADER = struct.Struct("<HBHHIQII")  # frame header (23 bytes) + chunk offset (4 bytes)
MAGIC = 0xCA4D


@dataclass
class Frame:
    first_ns: int
    last_ns: int
    capture_us: int
    length: int
    received: int = 0
    chunks: int = 0
    offsets: set = field(default_factory=set)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bind", default="127.0.0.1", help="local address (default 127.0.0.1)")
    ap.add_argument("--port", type=int, default=5602, help="UDP port (default 5602)")
    ap.add_argument("--interval", type=float, default=1.0, help="seconds between printed lines")
    ap.add_argument("--window", type=float, default=10.0, help="seconds of history for the best-frame baseline")
    ap.add_argument("--duration", type=float, default=0.0, help="stop after this many seconds (0 = run until Ctrl+C)")
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    sock.bind((args.bind, args.port))
    sock.settimeout(0.2)
    print(f"Listening on {args.bind}:{args.port} (NV12 over UDP). Ctrl+C to stop.")

    frames: dict[int, Frame] = {}
    history: deque[tuple[int, int]] = deque()  # (arrival_ns, raw_us)
    last_capture_us: int | None = None

    done = 0
    size_sum = 0
    chunks_sum = 0
    delay_sum_us = 0
    delay_max_us = 0
    span_sum_ns = 0
    span_max_ns = 0
    lost_frames = 0
    rate_start = time.perf_counter_ns()
    started = rate_start

    try:
        while True:
            now_ns = time.perf_counter_ns()
            if args.duration and (now_ns - started) / 1e9 >= args.duration:
                break

            try:
                data, _addr = sock.recvfrom(65535)
            except socket.timeout:
                data = None
            now_ns = time.perf_counter_ns()

            if data is not None and len(data) >= HEADER.size:
                magic, _fmt, _w, _h, seq, capture_us, length, offset = HEADER.unpack_from(data)
                if magic == MAGIC:
                    frame = frames.get(seq)
                    if frame is None:
                        frame = frames[seq] = Frame(first_ns=now_ns, last_ns=now_ns, capture_us=capture_us, length=length)
                    frame.last_ns = now_ns
                    if offset not in frame.offsets:
                        frame.offsets.add(offset)
                        frame.received += len(data) - HEADER.size
                        frame.chunks += 1

                    if frame.received == frame.length:
                        del frames[seq]
                        # Frames that started earlier and are still incomplete will not finish now.
                        stale = [k for k, f in frames.items() if f.first_ns < frame.first_ns]
                        for k in stale:
                            del frames[k]
                            lost_frames += 1

                        if last_capture_us is not None and frame.capture_us + 1_000_000 < last_capture_us:
                            history.clear()  # the sender restarted
                        last_capture_us = frame.capture_us
                        raw_us = frame.last_ns // 1000 - frame.capture_us
                        history.append((now_ns, raw_us))
                        while history and (now_ns - history[0][0]) / 1e9 > args.window:
                            history.popleft()
                        delay_us = raw_us - min(r for _, r in history)
                        delay_sum_us += delay_us
                        delay_max_us = max(delay_max_us, delay_us)

                        done += 1
                        size_sum += frame.received
                        chunks_sum += frame.chunks
                        span_ns = frame.last_ns - frame.first_ns
                        span_sum_ns += span_ns
                        span_max_ns = max(span_max_ns, span_ns)

            for k in [k for k, f in frames.items() if now_ns - f.last_ns > 1_000_000_000]:
                del frames[k]
                lost_frames += 1

            elapsed = (now_ns - rate_start) / 1e9
            if elapsed >= args.interval:
                if done:
                    print(
                        f"{done / elapsed:5.1f} fps | {size_sum / done / 1024:6.1f} KB/frame, "
                        f"{chunks_sum / done:5.1f} chunks | delay avg {delay_sum_us / done / 1000:6.2f} "
                        f"max {delay_max_us / 1000:6.2f} ms | assembly avg {span_sum_ns / done / 1e6:5.2f} "
                        f"max {span_max_ns / 1e6:5.2f} ms | lost {lost_frames} frames"
                    )
                else:
                    print(f"  0.0 fps | no complete frames | lost {lost_frames} frames")
                done = size_sum = chunks_sum = delay_sum_us = delay_max_us = 0
                span_sum_ns = span_max_ns = lost_frames = 0
                rate_start = now_ns
    except KeyboardInterrupt:
        pass
    finally:
        sock.close()


if __name__ == "__main__":
    main()
