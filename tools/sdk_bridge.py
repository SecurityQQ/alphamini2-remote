#!/usr/bin/env python3
"""A local stand-in for the robot's SDK port, bridged to the real MQTT channel.

The official `alphamini` SDK talks WebSocket to `<robot>:8800`, but this robot never
exposes that port — its commands go to UBTECH's MQTT broker instead. This listens on
localhost:8800, speaks the SDK's protocol and forwards what it understands to MQTT.

    python3 tools/sdk_bridge.py            # listens on 127.0.0.1:8800

Then point the SDK at the bridge instead of at a robot:

    import asyncio
    from mini.dns.dns_browser import WiFiDevice
    import mini.mini_sdk as MiniSdk

    async def main():
        dev = WiFiDevice(name="bridge", address="127.0.0.1", port=8800, s_type="", server="")
        await MiniSdk.connect(dev)
        await MiniSdk.play_action("Scared")
        await MiniSdk.move(3, 1)
        print(await MiniSdk.get_action_list())

    asyncio.run(main())

Supported: play_action (1), move (2), get_action_list (33), get_version (16).
Everything else answers "unsupported" (header target = -1), because those commands
were never observed on this robot's MQTT channel.
"""

import argparse
import base64
import hashlib
import json
import os
import socket
import struct
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from robotctl import Robot, SESSION, SERIAL, catalog, field, integer, read_varint  # noqa: E402

PLAY_ACTION = 1
MOVE_ROBOT = 2
GET_ACTION_LIST = 33
GET_VERSION = 16


def parse(data: bytes) -> dict:
    out, i = {}, 0
    while i < len(data):
        key, i = read_varint(data, i)
        number, kind = key >> 3, key & 7
        if kind == 0:
            value, i = read_varint(data, i)
        elif kind == 2:
            length, i = read_varint(data, i)
            value = data[i:i + length]
            i += length
        else:
            return out
        out.setdefault(number, []).append(value)
    return out


def text_of(fields: dict, number: int) -> str:
    return fields.get(number, [b''])[0].decode('utf-8', 'ignore')


def frame(command: int, ident: str, body: bytes, target: int = 0) -> str:
    header = field(1, ident.encode()) + integer(2, target) + integer(3, command)
    return base64.b64encode(field(1, header) + (field(2, body) if body else b'')).decode() + '&'


def read_frame(sock: socket.socket) -> tuple[int, bytes] | None:
    head = sock.recv(2)
    if len(head) < 2:
        return None
    opcode = head[0] & 0x0F
    length = head[1] & 0x7F
    if length == 126:
        length = struct.unpack('>H', sock.recv(2))[0]
    elif length == 127:
        length = struct.unpack('>Q', sock.recv(8))[0]
    mask = sock.recv(4) if head[1] & 0x80 else b''
    payload = b''
    while len(payload) < length:
        chunk = sock.recv(length - len(payload))
        if not chunk:
            return None
        payload += chunk
    if mask:
        payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
    return opcode, payload


def write_frame(sock: socket.socket, text: str) -> None:
    payload = text.encode()
    head = bytes([0x81])
    if len(payload) < 126:
        head += bytes([len(payload)])
    else:
        head += bytes([126]) + struct.pack('>H', len(payload))
    sock.sendall(head + payload)


class Bridge:
    def __init__(self, port: int):
        self.port = port
        self.robot = None
        self.lock = threading.Lock()

    def mqtt(self) -> Robot:
        if self.robot is None:
            self.robot = Robot(json.load(open(SESSION)))
            self.robot.subscribe(f'/wukong2/{SERIAL}/command_response')
            time.sleep(0.3)
        return self.robot

    def handle(self, command: int, body: bytes) -> bytes | None:
        """The SDK command turned into an MQTT command; None means "not supported"."""
        if command == PLAY_ACTION:
            name = text_of(parse(body), 1)
            entry = next((a for a in catalog() if a['actionName'] == name), None)
            if entry is None:
                entry = next((a for a in catalog() if name.lower() in a['actionName'].lower()), None)
            if entry is None:
                print(f"  play_action: no action named {name!r}")
                return integer(1, 0) + integer(2, 404)
            url, digest = entry['actionUrl'], entry['md5']
            kind = 0 if url else 1
            payload = (field(1, entry['resourceName'].encode()) + integer(2, kind) + integer(3, 0)
                       + field(4, url.encode()) + field(5, digest.encode()))
            print(f"  play_action {name} -> mqtt 319 {entry['resourceName']}")
            answer = self.mqtt().send(319, payload, wait=entry.get('actionDuration', 30000) / 1000 + 5)
            return integer(1, 1 if answer is not None else 0) + integer(2, 0)

        if command == MOVE_ROBOT:
            fields = parse(body)
            direction = fields.get(1, [0])[0]
            steps = fields.get(2, [1])[0]
            print(f"  move direction={direction} steps={steps} -> mqtt 707")
            answer = self.mqtt().send(707, field(1, integer(1, direction) + integer(2, 8)), wait=5)
            return integer(1, 1 if answer is not None else 0) + integer(2, 0)

        if command == GET_ACTION_LIST:
            entries = b''
            for a in catalog():
                info = (field(1, str(a['id']).encode()) + field(2, a['actionName'].encode())
                        + field(3, a['actionName'].encode()) + integer(4, 0))
                entries += field(1, info)
            print(f"  get_action_list -> {len(catalog())} actions")
            return entries + integer(2, 1) + integer(3, 0)

        if command == GET_VERSION:
            return field(1, b'v1.2.0.1') + integer(2, 1) + integer(3, 0)

        return None

    def serve_connection(self, conn: socket.socket) -> None:
        try:
            self._serve(conn)
        except (ConnectionResetError, BrokenPipeError, OSError) as error:
            print("connection dropped:", type(error).__name__)

    def _serve(self, conn: socket.socket) -> None:
        request = b''
        while b'\r\n\r\n' not in request:
            chunk = conn.recv(1)
            if not chunk:
                return
            request += chunk
        key = ''
        for line in request.split(b'\r\n'):
            if line.lower().startswith(b'sec-websocket-key'):
                key = line.split(b':', 1)[1].strip().decode()
        accept = base64.b64encode(hashlib.sha1(
            (key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()).decode()
        conn.sendall(('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n'
                      f'Connection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n').encode())
        print("SDK connected")

        while True:
            incoming = read_frame(conn)
            if incoming is None:
                print("SDK disconnected")
                return
            opcode, payload = incoming
            if opcode == 8:
                return
            if opcode == 9:
                conn.sendall(bytes([0x8A, len(payload)]) + payload)
                continue
            if opcode not in (1, 2):
                continue
            text = payload.decode('utf-8', 'ignore').rstrip('&')
            try:
                message = parse(base64.b64decode(text))
                header = parse(message.get(1, [b''])[0])
            except Exception as error:
                print("  bad frame:", error)
                continue
            ident = text_of(header, 1)
            command = header.get(3, [0])[0]
            body = message.get(2, [b''])[0]
            print(f"SDK cmd={command} id={ident} body={body.hex()[:60]}")
            with self.lock:
                reply = self.handle(command, body)
            if reply is None:
                print(f"  cmd={command} is not supported over MQTT")
                write_frame(conn, frame(command, ident, b'', target=-1))
            else:
                write_frame(conn, frame(command, ident, reply))

    def serve(self) -> None:
        server = socket.socket()
        server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        server.bind(('127.0.0.1', self.port))
        server.listen(4)
        print(f"SDK bridge listening on ws://127.0.0.1:{self.port}")
        while True:
            conn, _ = server.accept()
            threading.Thread(target=self.serve_connection, args=(conn,), daemon=True).start()


def main() -> int:
    parser = argparse.ArgumentParser(description='Local SDK port bridged to the robot MQTT channel')
    parser.add_argument('--port', type=int, default=8800)
    args = parser.parse_args()
    try:
        Bridge(args.port).serve()
    except KeyboardInterrupt:
        return 0
    return 0


if __name__ == '__main__':
    sys.exit(main())
