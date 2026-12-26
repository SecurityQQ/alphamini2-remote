#!/usr/bin/env python3
"""Turns the robot's ADB switch on the way UBTECH's own SDK does.

`mini.pkg_tool.switch_adb()` opens ws://<robot>:8801 and sends one message:
base64(Message{header{id, command=7}, bodyData=AdbSwitchRequest{open=true}}) + "&".
This does the same with no dependencies, no phone app and no account binding.

    python3 tools/enable_adb.py --ip "$ROBOT_IP"
    python3 tools/enable_adb.py --ip "$ROBOT_IP" --off

It needs the robot's package service on 8801 — the same one that installs Python
packages on the robot. Once the switch succeeds the robot shows an ADB interface
on USB (`adb devices`) and on most builds also listens on 5555.
"""

import argparse
import base64
import os
import socket
import struct
import sys

SWITCH_ADB = 7  # _PCPyCmdId.PYPI_SWITCH_ADB_REQUEST


def varint(value: int) -> bytes:
    out = b""
    while value > 0x7F:
        out += bytes([value & 0x7F | 0x80])
        value >>= 7
    return out + bytes([value])


def put_bytes(number: int, data: bytes) -> bytes:
    return varint(number << 3 | 2) + varint(len(data)) + data


def put_int(number: int, value: int) -> bytes:
    return varint(number << 3) + varint(value)


def switch_message(open_adb: bool) -> str:
    """Message{header{id, command}, bodyData{AdbSwitchRequest.open}} as the robot reads it."""
    header = put_bytes(1, b"0") + put_int(3, SWITCH_ADB)
    body = put_int(1, 1 if open_adb else 0)
    message = put_bytes(1, header) + put_bytes(2, body)
    return base64.b64encode(message).decode() + "&"


def fields(data: bytes) -> dict[int, list]:
    """The field map of one protobuf message: number -> the values it was sent with."""
    out: dict[int, list] = {}
    i = 0

    def number_at(start: int) -> tuple[int, int]:
        value = shift = 0
        while True:
            byte = data[start]
            start += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                return value, start

    while i < len(data):
        key, i = number_at(i)
        number, kind = key >> 3, key & 7
        if kind == 0:
            value, i = number_at(i)
        elif kind == 2:
            length, i = number_at(i)
            value = data[i:i + length]
            i += length
        elif kind == 1:
            value = data[i:i + 8]
            i += 8
        elif kind == 5:
            value = data[i:i + 4]
            i += 4
        else:
            raise ValueError(f"field {number} has type {kind}, which this tool doesn't read")
        out.setdefault(number, []).append(value)
    return out


def read_exactly(sock: socket.socket, count: int) -> bytes:
    data = b""
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            raise ConnectionError("the robot closed the connection")
        data += chunk
    return data


def ws_connect(host: str, port: int, timeout: float) -> socket.socket:
    sock = socket.create_connection((host, port), timeout)
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall((
        f"GET / HTTP/1.1\r\nHost: {host}:{port}\r\nUpgrade: websocket\r\n"
        f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\n"
        "Sec-WebSocket-Version: 13\r\n\r\n"
    ).encode())
    head = b""
    while b"\r\n\r\n" not in head:
        head += read_exactly(sock, 1)
    status = head.split(b"\r\n")[0]
    if b" 101 " not in status:
        raise ConnectionError(status.decode(errors="replace"))
    return sock


def ws_frame(opcode: int, payload: bytes) -> bytes:
    mask = os.urandom(4)
    head = bytes([0x80 | opcode])
    if len(payload) < 126:
        head += bytes([0x80 | len(payload)])
    elif len(payload) < 1 << 16:
        head += bytes([0x80 | 126]) + struct.pack(">H", len(payload))
    else:
        head += bytes([0x80 | 127]) + struct.pack(">Q", len(payload))
    return head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(payload))


def ws_send(sock: socket.socket, text: str) -> None:
    sock.sendall(ws_frame(1, text.encode()))


def ws_receive(sock: socket.socket) -> bytes | None:
    """The next text message, answering keep-alive pings; None when the robot closes."""
    while True:
        head = read_exactly(sock, 2)
        opcode = head[0] & 0x0F
        length = head[1] & 0x7F
        if length == 126:
            length = struct.unpack(">H", read_exactly(sock, 2))[0]
        elif length == 127:
            length = struct.unpack(">Q", read_exactly(sock, 8))[0]
        mask = read_exactly(sock, 4) if head[1] & 0x80 else b""
        payload = read_exactly(sock, length)
        if mask:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        if opcode == 9:
            sock.sendall(ws_frame(10, payload))
        elif opcode == 8:
            return None
        elif opcode in (1, 2):
            return payload


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--ip", required=True, help="the robot's address on this Wi-Fi")
    parser.add_argument("--port", type=int, default=8801, help="the package service, 8801 by default")
    parser.add_argument("--off", action="store_true", help="switch ADB off instead of on")
    parser.add_argument("--timeout", type=float, default=6, help="seconds to wait for the robot")
    args = parser.parse_args()

    try:
        sock = ws_connect(args.ip, args.port, args.timeout)
    except ConnectionRefusedError:
        print(f"{args.ip}:{args.port} refused the connection: the robot's package service is down,\n"
              "and ADB can only be switched from the robot's own app while it stays down.")
        return 1
    except (OSError, ConnectionError) as error:
        print(f"Can't talk to {args.ip}:{args.port}: {error}")
        return 1

    with sock:
        ws_send(sock, switch_message(not args.off))
        sock.settimeout(args.timeout)
        try:
            reply = ws_receive(sock)
        except socket.timeout:
            print("The robot took the command but never answered.")
            return 1

    if reply is None:
        print("The robot closed the connection without answering.")
        return 1

    text = reply.decode(errors="replace").rstrip("&")
    try:
        answer = fields(fields(base64.b64decode(text))[2][0])
    except (ValueError, KeyError, IndexError):
        print(f"The robot answered something this tool can't read: {text[:120]}")
        return 1

    worked = bool(answer.get(1, [0])[0])
    code = answer.get(2, [0])[0]
    state = "off" if args.off else "on"
    if worked:
        print(f"ADB is {state}. Plug the robot in and run: adb devices")
    else:
        print(f"The robot refused to switch ADB {state} (code {code}).")
    return 0 if worked else 1


if __name__ == "__main__":
    sys.exit(main())
