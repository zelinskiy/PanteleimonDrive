"""Read NV12 frames from a V4L2 capture device (/dev/video10 in the simulation).

The only thing the rest of the program needs from here is `read(timeout)` that
returns a Frame or None. A real camera or a GStreamer appsink can replace this
class without touching other modules.
"""

import fcntl
import mmap
import os
import select
import struct

from types_ import Frame

V4L2_BUF_TYPE_VIDEO_CAPTURE = 1
V4L2_MEMORY_MMAP = 1
V4L2_PIX_FMT_NV12 = int.from_bytes(b"NV12", "little")

BUFFER_SIZE = 88  # struct v4l2_buffer on 64-bit Linux
OFF_INDEX, OFF_TYPE, OFF_BYTESUSED, OFF_TIMESTAMP, OFF_MEMORY, OFF_OFFSET, OFF_LENGTH = 0, 4, 8, 24, 60, 64, 72
FORMAT_SIZE = 208  # struct v4l2_format


def _ioc(direction: int, number: int, size: int) -> int:
    return (direction << 30) | (size << 16) | (ord("V") << 8) | number


VIDIOC_G_FMT = _ioc(3, 4, FORMAT_SIZE)
VIDIOC_REQBUFS = _ioc(3, 8, 20)
VIDIOC_QUERYBUF = _ioc(3, 9, BUFFER_SIZE)
VIDIOC_QBUF = _ioc(3, 15, BUFFER_SIZE)
VIDIOC_DQBUF = _ioc(3, 17, BUFFER_SIZE)
VIDIOC_STREAMON = _ioc(1, 18, 4)


def _buffer_info(index: int) -> bytearray:
    info = bytearray(BUFFER_SIZE)
    struct.pack_into("<II", info, OFF_INDEX, index, V4L2_BUF_TYPE_VIDEO_CAPTURE)
    struct.pack_into("<I", info, OFF_MEMORY, V4L2_MEMORY_MMAP)
    return info


class V4l2Capture:
    def __init__(self, device: str = "/dev/video10", buffer_count: int = 4) -> None:
        self.fd = os.open(device, os.O_RDWR | os.O_NONBLOCK)
        try:
            self.width, self.height = self._read_format()
            self.buffers = self._allocate(buffer_count)
            for index in range(len(self.buffers)):
                fcntl.ioctl(self.fd, VIDIOC_QBUF, _buffer_info(index), True)
            fcntl.ioctl(self.fd, VIDIOC_STREAMON, struct.pack("<I", V4L2_BUF_TYPE_VIDEO_CAPTURE))
        except BaseException:
            os.close(self.fd)
            raise
        self.seq = 0

    def _read_format(self) -> tuple:
        fmt = bytearray(FORMAT_SIZE)
        struct.pack_into("<I", fmt, 0, V4L2_BUF_TYPE_VIDEO_CAPTURE)
        fcntl.ioctl(self.fd, VIDIOC_G_FMT, fmt, True)
        width, height, pixfmt, _field, bytesperline = struct.unpack_from("<IIIII", fmt, 8)
        if pixfmt != V4L2_PIX_FMT_NV12:
            raise RuntimeError(f"device format is {pixfmt.to_bytes(4, 'little')!r}, NV12 expected")
        if bytesperline != width:
            raise RuntimeError(f"line padding is not supported (bytesperline={bytesperline}, width={width})")
        return width, height

    def _allocate(self, count: int) -> list:
        request = bytearray(20)
        struct.pack_into("<III", request, 0, count, V4L2_BUF_TYPE_VIDEO_CAPTURE, V4L2_MEMORY_MMAP)
        fcntl.ioctl(self.fd, VIDIOC_REQBUFS, request, True)
        granted = struct.unpack_from("<I", request, 0)[0]
        buffers = []
        for index in range(granted):
            info = _buffer_info(index)
            fcntl.ioctl(self.fd, VIDIOC_QUERYBUF, info, True)
            length = struct.unpack_from("<I", info, OFF_LENGTH)[0]
            offset = struct.unpack_from("<I", info, OFF_OFFSET)[0]
            buffers.append(mmap.mmap(self.fd, length, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE, offset=offset))
        return buffers

    def read(self, timeout_s: float = 0.5):
        """Next frame, or None if nothing arrived within timeout_s."""
        ready, _, _ = select.select([self.fd], [], [], timeout_s)
        if not ready:
            return None
        info = _buffer_info(0)
        try:
            fcntl.ioctl(self.fd, VIDIOC_DQBUF, info, True)
        except BlockingIOError:
            return None
        index = struct.unpack_from("<I", info, OFF_INDEX)[0]
        used = struct.unpack_from("<I", info, OFF_BYTESUSED)[0]
        seconds, micros = struct.unpack_from("<qq", info, OFF_TIMESTAMP)
        data = bytes(self.buffers[index][:used])  # copy, then give the buffer back
        fcntl.ioctl(self.fd, VIDIOC_QBUF, _buffer_info(index), True)
        if used != self.width * self.height * 3 // 2:
            return None  # short frame: drop it
        self.seq += 1
        return Frame(self.width, self.height, data, self.seq, seconds * 1_000_000 + micros)

    def close(self) -> None:
        for buffer in self.buffers:
            buffer.close()
        os.close(self.fd)
