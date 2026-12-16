#!/usr/bin/env python3
"""Receive NV12 camera frames from the Stride simulator over a Hyper-V socket
and expose them as a V4L2 camera (v4l2loopback), keeping the capture time
written by the simulator in the V4L2 buffer timestamp.

Stream layout (little-endian), one record per frame:
    magic u16 (0xCA4D) | fmt u8 (1 = NV12) | width u16 | height u16 |
    seq u32 | capture_us u64 | len u32 | len bytes of NV12

capture_us is on the MAVLink time_boot clock of the simulator, not the clock of
this machine. It is passed through unchanged as buf.timestamp.

Linux only. Hyper-V sockets appear as AF_VSOCK in the guest (module hv_sock).
"""

import argparse
import errno
import fcntl
import mmap
import os
import socket
import struct
import sys
import time

HEADER = struct.Struct("<HBHHIQI")
MAGIC = 0xCA4D
FMT_NV12 = 1

V4L2_BUF_TYPE_VIDEO_OUTPUT = 2
V4L2_MEMORY_MMAP = 1
V4L2_FIELD_NONE = 1
V4L2_PIX_FMT_NV12 = int.from_bytes(b"NV12", "little")

BUFFER_SIZE = 88
BUFFER_OFFSETS = {"index": 0, "type": 4, "bytesused": 8, "flags": 12, "field": 16, "timestamp": 24, "memory": 60, "offset": 64, "length": 72}
FORMAT_SIZE = 208


def _ioc(direction: int, number: int, size: int) -> int:
    return (direction << 30) | (size << 16) | (ord("V") << 8) | number


VIDIOC_S_FMT = _ioc(3, 5, FORMAT_SIZE)
VIDIOC_REQBUFS = _ioc(3, 8, 20)
VIDIOC_QUERYBUF = _ioc(3, 9, BUFFER_SIZE)
VIDIOC_QBUF = _ioc(3, 15, BUFFER_SIZE)
VIDIOC_DQBUF = _ioc(3, 17, BUFFER_SIZE)
VIDIOC_STREAMON = _ioc(1, 18, 4)


def nv12_size(width: int, height: int) -> int:
    return width * height * 3 // 2


def read_exact(sock: socket.socket, count: int) -> bytearray:
    data = bytearray(count)
    view = memoryview(data)
    received = 0
    while received < count:
        chunk = sock.recv_into(view[received:], count - received)
        if chunk == 0:
            raise ConnectionError("peer closed the connection")
        received += chunk
    return data


class V4l2Output:
    def __init__(self, device: str, width: int, height: int, buffer_count: int) -> None:
        self.width = width
        self.height = height
        self.fd = os.open(device, os.O_RDWR)
        self._set_format()
        self.buffers = self._allocate(buffer_count)
        self.next_index = 0
        self.streaming = False

    def _set_format(self) -> None:
        fmt = bytearray(FORMAT_SIZE)
        struct.pack_into("<I", fmt, 0, V4L2_BUF_TYPE_VIDEO_OUTPUT)
        struct.pack_into(
            "<IIIIII",
            fmt,
            8,
            self.width,
            self.height,
            V4L2_PIX_FMT_NV12,
            V4L2_FIELD_NONE,
            self.width,
            nv12_size(self.width, self.height),
        )
        fcntl.ioctl(self.fd, VIDIOC_S_FMT, fmt, True)

    def _allocate(self, count: int) -> list:
        request = bytearray(20)
        struct.pack_into("<III", request, 0, count, V4L2_BUF_TYPE_VIDEO_OUTPUT, V4L2_MEMORY_MMAP)
        fcntl.ioctl(self.fd, VIDIOC_REQBUFS, request, True)
        granted = struct.unpack_from("<I", request, 0)[0]
        buffers = []
        for index in range(granted):
            info = self._new_buffer(index)
            fcntl.ioctl(self.fd, VIDIOC_QUERYBUF, info, True)
            length = struct.unpack_from("<I", info, BUFFER_OFFSETS["length"])[0]
            offset = struct.unpack_from("<I", info, BUFFER_OFFSETS["offset"])[0]
            buffers.append(mmap.mmap(self.fd, length, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE, offset=offset))
        return buffers

    def _new_buffer(self, index: int) -> bytearray:
        info = bytearray(BUFFER_SIZE)
        struct.pack_into("<II", info, BUFFER_OFFSETS["index"], index, V4L2_BUF_TYPE_VIDEO_OUTPUT)
        struct.pack_into("<I", info, BUFFER_OFFSETS["memory"], V4L2_MEMORY_MMAP)
        return info

    def push(self, data: bytearray, capture_us: int) -> None:
        index = self.next_index
        self.next_index = (index + 1) % len(self.buffers)
        self.buffers[index][: len(data)] = data
        info = self._new_buffer(index)
        struct.pack_into("<I", info, BUFFER_OFFSETS["bytesused"], len(data))
        struct.pack_into("<qq", info, BUFFER_OFFSETS["timestamp"], capture_us // 1_000_000, capture_us % 1_000_000)
        fcntl.ioctl(self.fd, VIDIOC_QBUF, info, True)
        if not self.streaming:
            fcntl.ioctl(self.fd, VIDIOC_STREAMON, struct.pack("<I", V4L2_BUF_TYPE_VIDEO_OUTPUT))
            self.streaming = True
        returned = self._new_buffer(0)
        try:
            fcntl.ioctl(self.fd, VIDIOC_DQBUF, returned, True)
        except OSError as error:
            if error.errno != errno.EAGAIN:
                raise

    def close(self) -> None:
        for buffer in self.buffers:
            buffer.close()
        os.close(self.fd)


class Stats:
    def __init__(self) -> None:
        self.started = time.monotonic()
        self.frames = 0
        self.lost = 0
        self.last_seq = None

    def add(self, seq: int) -> None:
        if self.last_seq is not None and seq != (self.last_seq + 1) & 0xFFFFFFFF:
            self.lost += (seq - self.last_seq - 1) & 0xFFFFFFFF
        self.last_seq = seq
        self.frames += 1

    def report_if_due(self) -> None:
        elapsed = time.monotonic() - self.started
        if elapsed < 1.0:
            return
        print(f"{self.frames / elapsed:.1f} fps, lost {self.lost}", flush=True)
        self.started = time.monotonic()
        self.frames = 0
        self.lost = 0


def serve_connection(connection: socket.socket, device: str, buffer_count: int) -> None:
    output = None
    stats = Stats()
    try:
        while True:
            magic, fmt, width, height, seq, capture_us, length = HEADER.unpack(read_exact(connection, HEADER.size))
            if magic != MAGIC or fmt != FMT_NV12 or length != nv12_size(width, height):
                raise ValueError(f"bad header: magic={magic:#x} fmt={fmt} {width}x{height} len={length}")
            data = read_exact(connection, length)
            if output is None or (output.width, output.height) != (width, height):
                if output is not None:
                    output.close()
                output = V4l2Output(device=device, width=width, height=height, buffer_count=buffer_count)
                print(f"output {device}: NV12 {width}x{height}", flush=True)
            output.push(data=data, capture_us=capture_us)
            stats.add(seq)
            stats.report_if_due()
    finally:
        if output is not None:
            output.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=5602, help="vsock port, 5602 = service id 000015e2-facb-11e6-bd58-64006a7986d3")
    parser.add_argument("--device", default="/dev/video10", help="v4l2loopback output device")
    parser.add_argument("--buffers", type=int, default=4, help="V4L2 buffers requested from the driver")
    args = parser.parse_args()

    listener = socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM)
    listener.bind((socket.VMADDR_CID_ANY, args.port))
    listener.listen(1)
    print(f"listening on vsock port {args.port}", flush=True)

    while True:
        connection, peer = listener.accept()
        print(f"connected: {peer}", flush=True)
        try:
            serve_connection(connection=connection, device=args.device, buffer_count=args.buffers)
        except (ConnectionError, ValueError, OSError) as error:
            print(f"connection ended: {error}", file=sys.stderr, flush=True)
        finally:
            connection.close()


if __name__ == "__main__":
    sys.exit(main())
