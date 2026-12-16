#!/usr/bin/env python3
"""Receive the RoverSim camera stream (RTP/JPEG, RFC 2435) and print per-frame delay.

The sender (Stride) and this script run on different clocks, so absolute latency
cannot be measured. The reported delay is relative: for each frame,

    raw = arrival time of its last packet - capture time written by the sender
    delay = raw - min(raw over the last --window seconds)

so it shows how much slower than the best recent frame each frame was (queueing,
encoding and network jitter). Only the Python standard library is needed.
"""

import argparse
import socket
import struct
import time
from collections import deque
from dataclasses import dataclass, field

RTP_HEADER = 12
JPEG_HEADER = 8
CAPTURE_TIME_EXT_ID = 1


@dataclass
class Frame:
    first_ns: int
    last_ns: int
    capture_us: int | None = None
    received_bytes: int = 0
    expected_bytes: int | None = None
    packets: int = 0
    seen_offsets: set = field(default_factory=set)


def parse_packet(data: bytes):
    """Return (seq, rtp_ts, marker, capture_us, jpeg_offset, payload_len) or None."""
    if len(data) < RTP_HEADER + JPEG_HEADER:
        return None
    b0, b1, seq, ts, _ssrc = struct.unpack_from(">BBHII", data, 0)
    if b0 >> 6 != 2 or (b1 & 0x7F) != 26:
        return None
    pos = RTP_HEADER + 4 * (b0 & 0x0F)
    capture_us = None
    if b0 & 0x10:
        profile, words = struct.unpack_from(">HH", data, pos)
        ext_end = pos + 4 + 4 * words
        if profile == 0xBEDE:
            p = pos + 4
            while p < ext_end:
                ext_id, length = data[p] >> 4, (data[p] & 0x0F) + 1
                if data[p] == 0:  # padding byte
                    p += 1
                    continue
                if ext_id == CAPTURE_TIME_EXT_ID and length == 8:
                    capture_us = struct.unpack_from(">Q", data, p + 1)[0]
                p += 1 + length
        pos = ext_end
    offset = (data[pos + 1] << 16) | (data[pos + 2] << 8) | data[pos + 3]
    jpeg_data_start = pos + JPEG_HEADER
    if offset == 0 and data[pos + 5] >= 128:
        # Quantization tables are in-band in the first packet.
        jpeg_data_start += 4 + struct.unpack_from(">H", data, jpeg_data_start + 2)[0]
    payload_len = len(data) - jpeg_data_start
    return seq, ts, bool(b1 & 0x80), capture_us, offset, payload_len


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
    print(f"Listening on {args.bind}:{args.port} (RTP/JPEG). Ctrl+C to stop.")

    frames: dict[int, Frame] = {}
    history: deque[tuple[int, int]] = deque()  # (arrival_ns, raw_us)
    last_capture_us: int | None = None
    last_seq: int | None = None

    # Counters for the current interval
    done = 0
    size_sum = 0
    packets_sum = 0
    delay_sum_us = 0
    delay_max_us = 0
    span_sum_ns = 0
    span_max_ns = 0
    lost_frames = 0
    lost_packets = 0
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

            if data is not None:
                parsed = parse_packet(data)
                if parsed is not None:
                    seq, ts, marker, capture_us, offset, payload_len = parsed
                    if last_seq is not None:
                        gap = (seq - last_seq - 1) & 0xFFFF
                        if gap < 0x8000:
                            lost_packets += gap
                    last_seq = seq

                    frame = frames.get(ts)
                    if frame is None:
                        frame = frames[ts] = Frame(first_ns=now_ns, last_ns=now_ns)
                    frame.last_ns = now_ns
                    if capture_us is not None:
                        frame.capture_us = capture_us
                    if offset not in frame.seen_offsets:
                        frame.seen_offsets.add(offset)
                        frame.received_bytes += payload_len
                        frame.packets += 1
                    if marker:
                        frame.expected_bytes = offset + payload_len

                    if frame.expected_bytes is not None and frame.received_bytes == frame.expected_bytes:
                        del frames[ts]
                        # Frames older than a completed one will not complete any more.
                        stale = [k for k, f in frames.items() if f.first_ns < frame.first_ns]
                        for k in stale:
                            del frames[k]
                            lost_frames += 1

                        if frame.capture_us is not None:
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
                        size_sum += frame.received_bytes
                        packets_sum += frame.packets
                        span_ns = frame.last_ns - frame.first_ns
                        span_sum_ns += span_ns
                        span_max_ns = max(span_max_ns, span_ns)
                    elif marker:
                        del frames[ts]
                        lost_frames += 1

            # Frames that never got their last packet
            for k in [k for k, f in frames.items() if now_ns - f.last_ns > 1_000_000_000]:
                del frames[k]
                lost_frames += 1

            elapsed = (now_ns - rate_start) / 1e9
            if elapsed >= args.interval:
                if done:
                    print(
                        f"{done / elapsed:5.1f} fps | {size_sum / done / 1024:6.1f} KB/frame, "
                        f"{packets_sum / done:4.1f} pkt | delay avg {delay_sum_us / done / 1000:6.2f} "
                        f"max {delay_max_us / 1000:6.2f} ms | assembly avg {span_sum_ns / done / 1e6:5.2f} "
                        f"max {span_max_ns / 1e6:5.2f} ms | lost {lost_frames} frames, {lost_packets} pkts"
                    )
                else:
                    print(f"  0.0 fps | no complete frames | lost {lost_frames} frames, {lost_packets} pkts")
                done = size_sum = packets_sum = delay_sum_us = delay_max_us = 0
                span_sum_ns = span_max_ns = lost_frames = lost_packets = 0
                rate_start = now_ns
    except KeyboardInterrupt:
        pass
    finally:
        sock.close()


if __name__ == "__main__":
    main()
