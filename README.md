# AlphaMini 2 remote

Reverse engineering of the UBTECH AlphaMini 2 humanoid robot (悟空2 / Wukong 2, 14 servos,
RK3566), and tools that control it from a Mac without the phone app.

UBTECH has published no SDK for this generation, and the robot exposes no local API. The
protocol here was recovered from one unit by intercepting the app's traffic (mitmproxy in
WireGuard mode), reading Bluetooth HCI logs and taking the Android app apart.

## What works

- **Control over MQTT.** `tools/robotctl.py` sends commands through the vendor's MQTT broker
  with a captured session: play any of the 41 catalogued actions, walk, read Wi-Fi state
  and device info. Checked on the live robot: it danced with the phone and the app closed.
- **SDK bridge.** `tools/sdk_bridge.py` listens on `localhost:8800`, speaks the protocol of
  the official first-generation `alphamini` Python SDK and forwards `play_action`, `move`,
  `get_action_list` and `get_version` to MQTT.
- **BLE handshake.** `tools/bleclient.swift` connects over CoreBluetooth and passes the
  robot's handshake without an account.
- **macOS app.** `App/` and `Core/` are a SwiftUI remote for robots that expose the SDK
  port. `tools/check.sh` tests the connection code against a stand-in robot
  (`tools/fake_robot.py`).

## What does not work

This unit never opens the SDK port (8800) or ADB, the REST request signature (`x-ubt-sign`)
is not solved, and text-to-speech goes through a separate transport that is not decoded.
[PROTOCOL.md](PROTOCOL.md) (in Russian) has the full notes: hardware, ports, the BLE frame
format, MQTT commands, and every dead end.

## Setup

```bash
cp .env.example .env        # your robot's serial number, MAC and IP
python3 tools/robotctl.py actions
python3 tools/robotctl.py action "Little Bounce"
python3 tools/robotctl.py walk 3 8
```

`robotctl.py` reads the session token from `~/.robot-session.json`, outside the repository.
Its docstring gives the format and PROTOCOL.md section 7 says how to capture one.

## Scope

This is interoperability research on a robot I own. No tokens, accounts or device
identifiers are in the repository. It is not affiliated with UBTECH.
