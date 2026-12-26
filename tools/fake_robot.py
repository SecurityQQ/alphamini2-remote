#!/usr/bin/env python3
"""A stand-in robot for testing without hardware. Python 3 + protoc, no packages.

    python3 tools/fake_robot.py [--port 8800] [--announce]

It speaks the same WebSocket protocol as UBTECH's SDK and prints every command.
Messages are decoded by protoc from the .proto text below, not by the app's own code,
so a mistake in the app's encoding shows up here.
"""
import argparse, base64, hashlib, json, pathlib, signal, socketserver, struct, subprocess, tempfile, threading, time

PROTO = """syntax = "proto3";
message MessageHeader { string id = 1; int32 target = 2; int32 command = 3; }
message Message { MessageHeader header = 1; bytes bodyData = 2; }
message PlayActionRequest { string actionName = 1; }
message MoveRobotRequest { int32 direction = 1; int32 step = 2; }
message ControlTTSRequest { string text = 1; int32 type = 2; }
message PlayExpressionRequest { string expressName = 1; int32 dirType = 2; }
message SetMouthLampRequest { int32 model = 1; int32 color = 2; int32 duration = 3; int32 breathDuration = 4;
  int32 redValue = 5; int32 greenValue = 6; int32 blueValue = 7; }
message ControlMouthRequest { bool isOpen = 1; }
message Empty {}
message Result { bool isSuccess = 1; int32 resultCode = 2; }
message Version { string version = 1; bool isSuccess = 2; int32 resultCode = 3; }
message ActionInfo { string id = 1; string cnName = 2; string enName = 3; int32 type = 4; }
message ActionList { repeated ActionInfo actionList = 1; bool isSuccess = 2; int32 resultCode = 3; }
"""
REQUESTS = {1: "PlayActionRequest", 2: "MoveRobotRequest", 3: "Empty", 4: "ControlTTSRequest",
            10: "PlayExpressionRequest", 11: "SetMouthLampRequest", 16: "Empty", 20: "Empty",
            22: "ControlMouthRequest", 33: "Empty"}
SLOW = {1: 1.5, 2: 1.5, 4: 1.5}
DIR = tempfile.TemporaryDirectory()
pathlib.Path(DIR.name, "p.proto").write_text(PROTO)


def protoc(flag, kind, data):
    return subprocess.run(["protoc", f"-I{DIR.name}", f"--{flag}={kind}", "p.proto"], input=data,
                          capture_output=True, check=True).stdout


def unpack(text):
    out = protoc("decode", "Message", base64.b64decode(text.rstrip("&"))).decode()
    get = lambda key: next((l.split(": ", 1)[1] for l in out.splitlines() if l.strip().startswith(key + ":")), None)
    body = get("bodyData")
    raw = protoc("encode", "Message", f"bodyData: {body}".encode()) if body else b""
    if raw:  # strip the field tag and length
        i = 1
        while raw[i] & 0x80: i += 1
        raw = raw[i + 1:]
    return json.loads(get("id") or '""'), int(get("command") or 0), raw


def answer(command):
    if command == 16: return protoc("encode", "Version", b'version: "stand-in" isSuccess: true')
    if command == 33:
        rows = [("001", "Wave"), ("002", "Nod"), ("003", "Bow"), ("004", "Stretch")]
        return protoc("encode", "ActionList", (" ".join(
            f'actionList {{ id: "{i}" enName: "{n}" }}' for i, n in rows) + " isSuccess: true").encode())
    return protoc("encode", "Result", b"isSuccess: true")


class Handler(socketserver.StreamRequestHandler):
    def frame(self, data, op=1):
        n = len(data)
        size = bytes([n]) if n < 126 else b"\x7e" + struct.pack("!H", n)
        with self.lock:
            self.wfile.write(bytes([0x80 | op]) + size + data)

    def handle(self):
        self.lock = threading.Lock()
        headers = {}
        self.rfile.readline()
        while (line := self.rfile.readline().strip()):
            k, v = line.decode().split(":", 1)
            headers[k.lower()] = v.strip()
        if "sec-websocket-key" not in headers: return
        key = headers["sec-websocket-key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        accept = base64.b64encode(hashlib.sha1(key.encode()).digest()).decode()
        self.wfile.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                          f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode())
        print("connected", flush=True)
        while len(head := self.rfile.read(2)) == 2:
            op, n = head[0] & 15, head[1] & 127
            if n == 126: n = struct.unpack("!H", self.rfile.read(2))[0]
            elif n == 127: n = struct.unpack("!Q", self.rfile.read(8))[0]
            mask = self.rfile.read(4)
            data = bytes(b ^ mask[i % 4] for i, b in enumerate(self.rfile.read(n)))
            if op == 8: break
            if op == 9: self.frame(data, 10)
            if op == 1: threading.Thread(target=self.command, args=(data.decode(),), daemon=True).start()
        print("disconnected", flush=True)

    def command(self, text):
        ident, command, body = unpack(text)
        kind = REQUESTS.get(command)
        shown = " ".join(protoc("decode", kind, body).decode().split()) if kind else "unsupported"
        print(f"command {command} {kind or ''} {{{shown}}}", flush=True)
        time.sleep(self.server.delay * SLOW.get(command, 0))
        reply = answer(command) if kind else b""
        escaped = "".join(f"\\{b:03o}" for b in reply)
        message = f'header {{ id: "{ident}" target: {0 if kind else -1} command: {command} }} bodyData: "{escaped}"'
        try: self.frame(base64.b64encode(protoc("encode", "Message", message.encode())) + b"&")
        except OSError: pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = daemon_threads = True


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: exit(0))
    signal.signal(signal.SIGINT, lambda *_: exit(0))
    a = argparse.ArgumentParser()
    a.add_argument("--port", type=int, default=8800)
    a.add_argument("--delay", type=float, default=1, help="0 answers slow commands at once")
    a.add_argument("--announce", action="store_true", help="show up in the app's robot list")
    a = a.parse_args()
    ad = subprocess.Popen(["dns-sd", "-R", "Edu_TEST-STANDIN", "_Edu_mini_channel_server._tcp", "local", str(a.port)],
                          stdout=subprocess.DEVNULL) if a.announce else None
    try:
        with Server(("0.0.0.0", a.port), Handler) as s:
            s.delay = a.delay
            print(f"stand-in robot on port {a.port}", flush=True)
            s.serve_forever()
    except KeyboardInterrupt: pass
    finally:
        if ad: ad.terminate()
