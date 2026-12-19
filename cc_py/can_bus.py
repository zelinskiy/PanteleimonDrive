"""Sends classic CAN frames over SocketCAN (Linux only, no extra packages)."""

import socket
import struct

CAN_FRAME_FORMAT = "=IB3x8s"


class CanBus:
    def __init__(self, interface: str = "vcan0") -> None:
        self.sock = socket.socket(socket.AF_CAN, socket.SOCK_RAW, socket.CAN_RAW)
        self.sock.bind((interface,))

    def send(self, can_id: int, data: bytes) -> None:
        if len(data) > 8:
            raise ValueError("classic CAN carries at most 8 data bytes")
        self.sock.send(struct.pack(CAN_FRAME_FORMAT, can_id, len(data), data.ljust(8, b"\x00")))

    def close(self) -> None:
        self.sock.close()
