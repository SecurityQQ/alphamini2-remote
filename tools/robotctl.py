#!/usr/bin/env python3
"""Sends commands to the robot through UBTECH's MQTT broker.

The app talks to the robot over MQTT (TLS on 8884) with the account's session token,
and the robot answers on a companion topic. This does the same from any machine, so the
phone and the app are not needed.

Credentials come from `~/.robot-session.json`, captured once with mitmproxy:

    {"authorization": "<session token>",
     "mqtt": {"host": "47.236.252.76", "port": 8884, "sni": "zxlab-sg.ubtrobot.com",
              "clientId": "<user-id>_<uuid>", "username": "980020054&<user-id>&2", "password": "<token>"}}

    python3 tools/robotctl.py info                       # Wi-Fi state and version
    python3 tools/robotctl.py cmd 696                    # any command number, empty body
    python3 tools/robotctl.py action dance_0002.xml <url> <hash>
    python3 tools/robotctl.py walk 3 8                   # direction 1..4, speed
    python3 tools/robotctl.py adb on 120                 # ADB and root over USB for 120 minutes
    python3 tools/robotctl.py adb off
    python3 tools/robotctl.py say "Hello"                # the robot's own voice

The robot's serial number comes from the `ROBOT_SERIAL` environment variable, or from a
`.env` file in the repository root (see `.env.example`).

Known commands: 68 Wi-Fi state, 696 device info, 319 play action, 707 move, 4001 "my IP",
308 ADB and root, 10090 speak. 308 sends no answer, so check it with `adb devices`.
The robot answers in `/wukong2/<serial>/command_response` with the same command number.
"""

import json
import os
import socket
import ssl
import sys
import time

SESSION = os.path.expanduser('~/.robot-session.json')
CATALOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'actions.json')


def setting(name: str) -> str:
    """A value from the environment, or from `.env` in the repository root."""
    if name in os.environ:
        return os.environ[name]
    env = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), '.env')
    if os.path.exists(env):
        for line in open(env):
            key, _, value = line.strip().partition('=')
            if key == name:
                return value.strip('"\'')
    raise SystemExit(f'{name} is not set; copy .env.example to .env and fill it in')


SERIAL = setting('ROBOT_SERIAL')


def catalog() -> list:
    return json.load(open(CATALOG))['data']


def catalog_entry(query: str) -> tuple[str, str, str]:
    """The robot wants the XML name, the archive URL and its md5, not the pretty name."""
    hits = [a for a in catalog()
            if query.lower() in a['actionName'].lower() or query.lower() in a['resourceName'].lower()]
    if not hits:
        raise SystemExit(f"no action matches {query!r}; run `robotctl.py actions` for the list")
    if len(hits) > 1:
        names = ', '.join(a['actionName'] for a in hits)
        raise SystemExit(f"{query!r} matches several actions: {names}")
    a = hits[0]
    return a['resourceName'], a['actionUrl'], a['md5']


def varint(value: int) -> bytes:
    out = b''
    while value > 0x7F:
        out += bytes([value & 0x7F | 0x80])
        value >>= 7
    return out + bytes([value])


def text(value: str) -> bytes:
    data = value.encode()
    return len(data).to_bytes(2, 'big') + data


def field(number: int, data: bytes) -> bytes:
    return varint(number << 3 | 2) + varint(len(data)) + data


def integer(number: int, value: int) -> bytes:
    return varint(number << 3) + varint(value)


def command_packet(command: int, body: bytes, sequence: int) -> bytes:
    """Message{header{command, sequence, timestamp}, body} — the robot's wire format."""
    header = integer(1, command) + integer(2, sequence) + integer(3, int(time.time() * 1000))
    message = field(1, header)
    return message + (field(2, body) if body else b'')


def adb_body(enable: bool, minutes: int, now: int) -> bytes:
    """AbdRootRequest: the robot switches both off by itself after end - create."""
    flag = 1 if enable else 0
    body = (integer(1, now) + integer(2, now) + integer(3, now + minutes * 60_000)
            + integer(4, minutes) + integer(5, flag) + integer(6, flag))
    for allowed in ('install', 'push', 'pull') if enable else ():
        body += field(7, allowed.encode())
    return body


def say_body(words: str) -> bytes:
    return field(1, words.encode()) + integer(2, 1)


def read_varint(data: bytes, i: int) -> tuple[int, int]:
    value = shift = 0
    while True:
        byte = data[i]
        i += 1
        value += (byte & 0x7F) << shift
        shift += 7
        if not byte & 0x80:
            return value, i


def take_packet(buffer: bytes) -> tuple[int, bytes, bytes] | None:
    """Splits the first whole MQTT packet off the buffer: type, body, the rest.

    Every type has to be taken off: a SUBACK left at the front hides all answers behind it.
    """
    length = shift = 0
    for i in range(1, len(buffer)):
        length |= (buffer[i] & 0x7F) << shift
        shift += 7
        if not buffer[i] & 0x80:
            end = i + 1 + length
            return (buffer[0] >> 4, buffer[i + 1:end], buffer[end:]) if len(buffer) >= end else None
    return None


class Robot:
    def __init__(self, session: dict):
        mqtt = session['mqtt']
        context = ssl.create_default_context()
        raw = socket.create_connection((mqtt['host'], mqtt['port']), timeout=15)
        self.socket = context.wrap_socket(raw, server_hostname=mqtt['sni'])
        self.socket.sendall(self._connect_packet(mqtt))
        self.socket.settimeout(15)
        ack = self.socket.recv(256)
        if ack[0] != 0x20 or ack[3] != 0:
            raise SystemExit(f"broker refused the connection: {ack.hex()}")
        self.sequence = 100

    @staticmethod
    def _connect_packet(mqtt: dict) -> bytes:
        variable = text('MQTT') + bytes([5, 0xC2]) + (30).to_bytes(2, 'big')
        variable += b'\x05\x11\x00\x00\x1c\x20'  # session expiry interval, 7200 s
        payload = text(mqtt['clientId']) + text(mqtt['username']) + text(mqtt['password'])
        body = variable + payload
        return b'\x10' + varint(len(body)) + body

    def subscribe(self, topic: str) -> None:
        payload = (7).to_bytes(2, 'big') + b'\x00' + text(topic) + b'\x00'
        self.socket.sendall(b'\x82' + varint(len(payload)) + payload)

    def publish(self, topic: str, payload: bytes) -> None:
        body = text(topic) + b'\x00' + payload
        self.socket.sendall(b'\x30' + varint(len(body)) + body)

    def close(self) -> None:
        try:
            self.socket.sendall(b'\xe0\x00')  # DISCONNECT
        except OSError:
            pass
        self.socket.close()

    def watch(self, seconds: float) -> None:
        """Prints everything the robot publishes for the given number of seconds."""
        end = time.time() + seconds
        buffer = b''
        while time.time() < end:
            self.socket.settimeout(max(0.5, min(2.0, end - time.time())))
            try:
                chunk = self.socket.recv(8192)
            except socket.timeout:
                continue
            if not chunk:
                print("the broker closed the connection")
                return
            buffer += chunk
            while taken := take_packet(buffer):
                kind, packet, buffer = taken
                if kind != 3:  # only PUBLISH carries data
                    continue
                topic_length = (packet[0] << 8) | packet[1]
                topic = packet[2:2 + topic_length].decode('utf-8', 'ignore')
                properties, j = read_varint(packet, 2 + topic_length)
                data = packet[j + properties:]
                shown = ''.join(chr(b) if 32 <= b < 127 else '.' for b in data)
                print(f"{time.strftime('%H:%M:%S')} {topic} ({len(data)}B)")
                print(f"    {data.hex()[:160]}")
                if shown.strip('.'):
                    print(f"    {shown[:200]}")

    def send(self, command: int, body: bytes = b'', wait: float = 8) -> bytes | None:
        self.sequence += 1
        self.publish(f'/wukong2/{SERIAL}/command', command_packet(command, body, self.sequence))
        print(f">>> command {command}, sequence {self.sequence}")
        buffer = b''
        end = time.time() + wait
        while time.time() < end:
            try:
                chunk = self.socket.recv(4096)
            except socket.timeout:
                break
            if not chunk:
                break
            buffer += chunk
            while taken := take_packet(buffer):
                kind, packet, buffer = taken
                if kind != 3:  # only PUBLISH carries data
                    continue
                topic_length = (packet[0] << 8) | packet[1]
                topic = packet[2:2 + topic_length].decode('utf-8', 'ignore')
                properties, j = read_varint(packet, 2 + topic_length)
                data = packet[j + properties:]
                print(f"<<< {topic}  {data.hex()}")
                return data
        return None


def main() -> int:
    if len(sys.argv) < 2:
        return print(__doc__) or 1

    if sys.argv[1] == 'actions':
        for a in catalog():
            seconds = a.get('actionDuration', 0) // 1000
            print(f"{a['actionName']:<30} {a.get('actionType', ''):<8} "
                  f"{a['resourceName']:<22} {seconds:>3}s")
        return 0

    if sys.argv[1] == 'watch':
        seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 120
        session = json.load(open(SESSION))
        robot = Robot(session)
        for topic in (f'/wukong2/{SERIAL}/command_response',
                      f'/wukong2/{SERIAL}/event',
                      f'/{SERIAL}/onlinestatus'):
            robot.subscribe(topic)
        print(f"listening to the robot's topics for {seconds} s: talk to it, press its buttons")
        robot.watch(seconds)
        robot.close()
        return 0

    session = json.load(open(SESSION))
    robot = Robot(session)
    robot.subscribe(f'/wukong2/{SERIAL}/command_response')
    time.sleep(0.5)

    what = sys.argv[1]
    if what == 'info':
        robot.send(68)
    elif what == 'cmd':
        body = bytes.fromhex(sys.argv[3]) if len(sys.argv) > 3 else b''
        robot.send(int(sys.argv[2]), body)
    elif what == 'action':
        name, url, digest = catalog_entry(sys.argv[2])
        # Built-in .ubx actions have no archive to fetch; the app marks them with field 2 = 1.
        kind = 0 if url else 1
        print(f"action: {name}  {url.rsplit('/', 1)[-1] or '(built-in)'}  kind={kind}")
        body = (field(1, name.encode()) + integer(2, kind) + integer(3, 0)
                + field(4, url.encode()) + field(5, digest.encode()))
        robot.send(319, body, wait=60)
    elif what == 'walk':
        body = field(1, integer(1, int(sys.argv[2])) + integer(2, int(sys.argv[3])))
        robot.send(707, body, wait=20)
    elif what == 'adb' and sys.argv[2:3] in (['on'], ['off']):
        minutes = int(sys.argv[3]) if len(sys.argv) > 3 else 120
        robot.send(308, adb_body(sys.argv[2] == 'on', minutes, int(time.time() * 1000)), wait=3)
    elif what == 'say' and len(sys.argv) > 2:
        robot.send(10090, say_body(sys.argv[2]), wait=20)
    else:
        return print(__doc__) or 1
    robot.close()
    return 0


if __name__ == '__main__':
    sys.exit(main())
