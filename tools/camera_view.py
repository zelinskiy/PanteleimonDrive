#!/usr/bin/env python3
"""Show the RoverSim camera stream (raw NV12 over UDP chunks) in a window.

Needs: pip install opencv-python numpy
Chunk layout is the same as in camera_latency.py. Press q or Esc in the window to quit.
"""

import argparse
import socket
import struct
import time

import cv2
import numpy as np

HEADER = struct.Struct("<HBHHIQII")
MAGIC = 0xCA4D
FMT_NV12 = 1
WINDOW = "RoverSim camera (NV12)"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bind", default="127.0.0.1", help="local address (default 127.0.0.1)")
    ap.add_argument("--port", type=int, default=5602, help="UDP port (default 5602)")
    ap.add_argument("--scale", type=int, default=2, help="window size multiplier (default 2)")
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
    sock.bind((args.bind, args.port))
    sock.settimeout(0.05)
    print(f"Listening on {args.bind}:{args.port}. Press q or Esc in the window to quit.")

    waiting = np.zeros((240, 320, 3), np.uint8)
    cv2.putText(waiting, "Waiting for stream...", (40, 125), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 1)
    cv2.imshow(WINDOW, cv2.resize(waiting, None, fx=args.scale, fy=args.scale))
    cv2.waitKey(1)

    seq_buffers: dict[int, tuple[bytearray, int, int, int]] = {}  # seq -> (data, received, width, height)
    last_shown = -1
    shown = 0
    stats_start = time.perf_counter()

    while True:
        frame_shown = False
        try:
            data, _ = sock.recvfrom(65535)
        except socket.timeout:
            data = None

        if data is not None and len(data) >= HEADER.size:
            magic, fmt, width, height, seq, _capture_us, length, offset = HEADER.unpack_from(data)
            if magic == MAGIC and fmt == FMT_NV12 and length == width * height * 3 // 2:
                buf, received, w, h = seq_buffers.get(seq, (bytearray(length), 0, width, height))
                chunk = data[HEADER.size:]
                if offset + len(chunk) <= length:
                    buf[offset:offset + len(chunk)] = chunk
                    received += len(chunk)
                seq_buffers[seq] = (buf, received, w, h)

                if received == length and seq > last_shown:
                    last_shown = seq
                    yuv = np.frombuffer(buf, dtype=np.uint8).reshape(h * 3 // 2, w)
                    bgr = cv2.cvtColor(yuv, cv2.COLOR_YUV2BGR_NV12)
                    if args.scale != 1:
                        bgr = cv2.resize(bgr, None, fx=args.scale, fy=args.scale, interpolation=cv2.INTER_NEAREST)
                    cv2.imshow(WINDOW, bgr)
                    shown += 1
                    frame_shown = True
                    for k in [k for k in seq_buffers if k <= seq]:
                        del seq_buffers[k]

        if len(seq_buffers) > 8:
            for k in sorted(seq_buffers)[:-4]:
                del seq_buffers[k]

        now = time.perf_counter()
        if now - stats_start >= 1.0:
            print(f"{shown / (now - stats_start):.1f} fps")
            shown = 0
            stats_start = now

        # waitKey is slow on Windows, so call it only when there is nothing more to read right now.
        if data is None or frame_shown:
            key = cv2.waitKey(1) & 0xFF
            if key in (ord("q"), 27):
                break

    cv2.destroyAllWindows()
    sock.close()


if __name__ == "__main__":
    main()
