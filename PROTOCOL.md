# AlphaMini 2 (GLOWK): how it is built and how to talk to it

The result of reverse engineering one particular unit. Everything below was either measured on
the live robot or taken out of its app and the official UBTECH SDK. It is marked what has been
checked and what has not.

> The serial number, MAC and IP of the particular robot are not kept in the repository: they are in `.env`
> (see `.env.example`) as `ROBOT_SERIAL`, `ROBOT_MAC`, `ROBOT_IP`. Below they are referred to by these names.

## 0. Update 2026-12-28: ADB, root and speech are turned on by commands (checked on the robot)

Source: decompilation of the official AlphaMini 2 firmware **v1.6.0.3** (UBTECH's public CDN,
`WK2-OTA-20260812-V1.6.0.3.zip`, 1,181,357,667 bytes). Both commands were checked on our robot
with v1.2.0.1: 308 gave ADB, then `adb root` gave `uid=0`; 10090 played the text (about 0.9 s
from sending to TTS until playback started, from the log, one measurement). The robot's volume was 0
(`settings get system volume_music_speaker`), so this was not checked by ear.

**Do not flash 1.6.0.3 onto this robot.** Ours is a separate international branch
(`AlphaMini2_SEA_20261102`, `ro.sys.ubt.country=overseas`), built later than the Chinese 1.6.0.3.

| cmd | what | body |
|---|---|---|
| **308** | ADB and root (`AdbRootManagerHandler`) | `{1: id, 2: created_ms, 3: end_ms, 4: duration, 5: adb 0/1, 6: root 0/1, 7: "install" / "push" / "pull"}` |
| **10090** | say a text (`RTAVPlayTtsHandler`) | `{1: text, 2: isStart}` |

- The topic is the same: `/wukong2/<serial>/command`. Command 316 exists in the code but is not in the MQTT map.
- 308 does not reply. To check: `adb devices`; the USB PID changes from `0007` to `0006`.
- The duration = (field 3 − field 2) in minutes, minimum 3. When it runs out, the robot turns ADB and root off by itself.
- `ro.debuggable=1`, `ro.adb.secure` is not set: there is no need to confirm the key on the screen.
- root switches SELinux to permissive (`ubt.ctrl.authority=1`).
- The persistent state is kept in `/private/ubt_config/switch`: **if the file is missing, ADB is turned on at boot**.
  The timeout and the "turn off" command create the file again.
- The UART console (ttyFIQ0) accepts input only when ADB is on, so UART without ADB
  most likely will not help. The fallback, which needs disassembly: RK3566 maskrom.
- `verifiedbootstate=orange` is hard-coded in the kernel cmdline; on the robot `ro.boot.verifiedbootstate`
  is also `orange`. Flashing our own image has not been tried.
- The `switch` file exists on the robot, so after a reboot ADB is off: command 308 has to be repeated.

```bash
python3 tools/robotctl.py adb on 120
adb devices
python3 tools/robotctl.py say "Hello"
```

## 1. Hardware and network

| What | Value |
|---|---|
| Model | UBTECH AlphaMini 2 (Chinese: 悟空2 / Wukong 2), internal service prefix `GLOWK` |
| Serial number | `$ROBOT_SERIAL` |
| SoC | Rockchip RK3566 (4×Cortex-A55 1.8 GHz, Mali-G52, NPU 0.8 TOPS), Android 11 |
| Power | PMIC RK809-5 (Rockchip) |
| Memory | LPDDR4 16 Gbit (GDB4CBQN-MK) + **eMMC 32 GB** (Phison PTE7A0YJ-32GE) |
| Wi-Fi / BT | 欧智通 6222B-SRC module based on **Realtek RTL8822CS**, Wi-Fi 2.4/5 GHz + **Bluetooth 5.0** |
| Sound | 4 microphones in a ring array + Everest ES7210 ADC |
| Screen | two "eye" displays, SGM3132 backlight driver |
| Motion board | a separate **GD32F303** MCU (Cortex-M4): kinematics of the 14 servos; the RK3566 only tells it "which action" |
| Servos | 14, each with a GD32E230 + a brushless motor + a magnetic encoder |
| Charging | SGM41575 (1–4 Li-Ion cells, up to 5 A) |
| USB | VID `0x2207` (Rockchip), PID `0x0007`, product string `AlphaMini2` |
| Wi-Fi MAC | `$ROBOT_MAC` |
| IP | `$ROBOT_IP`, mDNS name `Android.local` |

### Ports (full scan 1–65535)

**Only 6100 and 6105** are open. Both accept TCP and stay silent: they swallow 8 MB of data
and answer none of the 10 framings tried (WebSocket handshake, TLS
ClientHello, adb `CNXN`, MQTT CONNECT, HTTP/1.0, RTSP, HTTP/2 preface, protobuf with
a BE/LE length prefix, base64+`&`, 1 KB of junk). This is not the SDK.

Closed (RST): `8800` (SDK WebSocket), `8801` (package/ADB service), `5555` (adb),
`8022` (Termux sshd).

### mDNS

```
_GLOWK_mini_channel_server._tcp  → Android.local:<random port>   (50991, 51164: changes at boot)
_GLOWK_wukong2-service._tcp      → Android.local:12768  (TXT: ip=$ROBOT_IP)
```

Both advertised ports are **closed from outside**: the channel server listens only on `127.0.0.1`
(the port is ephemeral and changes at every reboot, which is a sign of a bind to loopback).
So the robot advertises services that are not on the network.

### The "not bound" state (after unbind)

Checked: after unbinding, the robot **leaves Wi-Fi completely**: `$ROBOT_IP` stops
answering ICMP, ARP is empty, a full subnet scan does not see it. In this
state there are **zero** network ports. Only BLE remains (name `GLOWK_$ROBOT_SERIAL`), plus, possibly,
its own access point (on macOS the SSID name cannot be read without the location permission).

Conclusion: unbinding **does not open** network access, it closes it. The value of the unbound
state is different: in it all commands have to go over BLE (the app has no other way),
so they can be intercepted.

### USB

One configuration, one interface: **MTP**. There is no ADB interface (so debugging
is off). On macOS the system PTP stack holds the interface and `libmtp` cannot claim it
(`libusb_claim_interface() = -3`), so files cannot be read that easily.

## 2. The app

Package: **`com.ubttechinc.alpha.mini.wk_robot2_oversea`**, "AI WUKONG ROBOT", version
1.2.2 (40). Flutter, built **only for 32-bit ARM** (`armeabi-v7a`), requires
`android.hardware.bluetooth_le`.

### Cloud API (REST)

Hosts: `apis.ubtrobot.com`, `zxlab-sg.ubtrobot.com`, `assets-new.ubtrobot.com`.

```
/common-user-server/user/email|google|apple/login, /token/refreshToken
/wukong2-server/relation/registerRobot      ← this is what "bind" is
/wukong2-server/relation/getRobots, /unbind, /getBindUsers
/wukong2-server/ai-setting/*, /task/info, /action/resource/all
/wukong2-server/uagent/token/create         ← issues a token to the AI agent
```

**The API has no endpoint at all for ADB, debugging or a developer mode.**

### Control channels

- **Cloud: MQTT** (the `mqtt5` package) + protobuf. While the robot is bound and online,
  this is how the app sends commands. Confirmed by experiment: during all the time
  actions were being pressed, the Bluetooth HCI log had **zero** ATT packets.
- **BLE** (`flutter_blue_plus`): setup (Wi-Fi scan, passing the password,
  binding), and also some separate commands such as issuing the agent token.
- The robot has no local HTTP/WebSocket API at all.

### What the app does not have

Not one `USB Debugging` string, no `adb`, no `tcpip`/`5555`: checked across all `classes*.dex`,
`libapp.so` and the resources. The documented trick of the first Mini (10 taps on the "Android
version") is **absent** from this build, not hidden.

## 3. Cloud API (intercepted through a proxy)

The app talks to `https://zxlab-sg.ubtrobot.com` (IP `47.236.252.76`, Alibaba Cloud SG).
It could be intercepted only through mitmproxy in **WireGuard** mode: the app ignores the iOS
system HTTP proxy, because Dart's HTTP client (`dart:io`) does not read the proxy settings.

Headers of every request:

```
authorization:   <session token, 66 characters, URL-encoded>
x-ubt-sign:      <md5> <timestamp_ms> <nonce> v2
x-ubt-deviceid:  <device-id>
x-ubt-appid:     980020080
x-ubt-api-version: v1
product:         12012
langcode:        en
content-type:    application/json
```

Calls observed:

| Method | Path | Body |
|---|---|---|
| POST | `/wukong2-server/relation/unbind` | `{"robotUserId":"$ROBOT_SERIAL","clearData":1}` |
| POST | `/wukong2-server/relation/registerRobot` | `{"serialNumber":"$ROBOT_SERIAL"}` |
| GET | `/wukong2-server/relation/getBindUsers` | — |
| GET | `/wukong2-server/ai-setting/settings` | — |
| GET | `/wukong2-server/order/getOrderDetail` | — |
| GET | `/zxlab-ota-server/version/upgradable…` | — |

The `registerRobot` response:

```json
{"code":0,"message":"success","data":{
  "soulId":"…", "userId":<user-id>, "deviceId":"$ROBOT_SERIAL",
  "uagentToken":"…", "expireAt":1798777662256, "uagentRefreshToken":"…"}}
```

The session token and the uagent tokens are kept **outside the repository**: `~/.robot-session.json` (mode 600).

Not worked out yet:

- `x-ubt-sign` is a signature of the form `md5 timestamp nonce v2`; the algorithm is unknown, and without it
  our own requests to the API may fail (it has to be checked whether the signature is really required).
- **Action commands** (dance, step, head turn) did not appear in the capture; they still
  have to be caught by pressing actions while the tunnel is on.

## 4. BLE protocol (the main part)

### GATT

```
name:      GLOWK_$ROBOT_SERIAL        (advertising service 07303E62-CB70-38D8-8F5C-40C062145442)
service:   10057E66-28BD-4C3E-A030-08B4982739BC
  write:   D2F9FF26-AD08-4BD3-8436-9B8F33BDEA76   [read, write]
  replies: 7E0DFFA2-C44F-48AC-A39E-3FCE46D9AABB   [indicate]
```

### Frame

```
FB BF 01 <len16 BE = len(body) + 4> <body>
body = protobuf Message + 0x01 + 0xED
```

Check on the intercepted frame `{"co":1}`: body 25 bytes, `len16 = 0x1d = 29 = 25 + 4`,
total frame size 30 bytes.

`Message` is protobuf:

```
field 1 (bytes): header
    field 1 (varint): id        — 0 for the handshake, 32 for commands; +1000 in the reply
    field 2 (varint): target    — message counter, 1,2,3…; echoed in the reply
    field 3 (varint): command   — 1 for requests and replies
field 2 (bytes): body
    field 1 (bytes): payload (JSON)
    field 2 (varint): 168       — constant in all commands
```

### Transfer over BLE

The frame is cut into chunks of **12 bytes**, and each one gets a tail
`<tag, 2 bytes><chunk number, 2 bytes BE>`:

```
chunk = 12 bytes of the frame + tag + seq
```

- the tag of requests: `3D A0` (constant);
- the tag of the robot's replies: its own for each message (`1F 64`, `7E 35`, `11 53` …),
  it does not affect reception and is dropped;
- `seq` starts from 1 for each new message.

Example (handshake, 4 chunks):

```
fbbf0100260a060800100120 3da0 0001
0112160a027a68120776322e 3da0 0002
322e313118f2092202434e28 3da0 0003
0101ed                   3da0 0004
```

### Handshake

Request (what the app sends; `id=0, target=1, command=1`):

```
0a 06 08 00 10 01 20 01            header
12 16                               body (22 bytes)
   0a 02 7a 68                     field1 = "zh"        (language)
   12 07 76 32 2e 32 2e 31 31      field2 = "v2.2.11"   (app version)
   18 f2 09                        field3 = 1266        (versionCode)
   22 02 43 4e                     field4 = "CN"        (country)
   28 01                           field5 = 1
```

The robot's reply (`id=1000, command=1`):

```
field1 = 1                  isSuccess
field3 = "US"               country
field5 = "v0.0.0"           version
field6 = 2
field9 = "<UUID>"           session identifier, e.g. 00000000-0000-0000-0000-000000000000
field10 = "0"
```

**Checked:** the robot accepts this handshake when it is sent from a Mac through CoreBluetooth,
and replies with `isSuccess=1` + a session UUID. So a third-party client passes authorization
without an account and without the app.

### Commands

Format: `header{id:32, target:N, command:1}`, the body is JSON `{"co":<code>, ...}`,
the reply is `{"co":<code+100>, "cd":<result code>}`.

Known codes (from an intercepted setup session):

| co | what | reply |
|---|---|---|
| 1 | start a Wi-Fi scan | 101, a stream of `{"co":101,"p":"[{l,s,b,c,o,u,g}]"}` |
| 4 | time zone/country/city `{"co":4,"timezone":…,"countryCode":…,"city":…}` | 104 `{"co":104,"cd":0}` |
| 5 | status `{"co":5}` | 105 `{"co":105,"cd":0,"sim","wio","mio","wsc"}` |
| 9 | issue an agent token `{"co":9,"s":"1","agentToken":"…"}` | 109 |

Movement and action codes **did not appear** in the capture: they go through the cloud.
In UBTECH's schemas (the `mini` SDK) movements are described as
`MoveRobotRequest{direction(1), step(2)}`, directions: `1` left, `2` right,
`3` forward, `4` back; in the SDK this is command `2`.

## 5. MQTT command channel (works, checked)

While the robot is bound and online, commands go neither over BLE nor over REST, but over MQTT:

```
host:  47.236.252.76
port:  8884
TLS:   yes, TLS 1.3, SNI zxlab-sg.ubtrobot.com   (the broker drops a plaintext connection)
```

MQTT v5, `clean start`, session expiry 7200. CONNECT parameters (from the capture):

```
clientId: <user-id>_<device-id>
username: 980020054&<user-id>&2
password: <the same session token as in authorization>
```

Topics:

```
/wukong2/<serial>/command                 ← commands to the robot
/wukong2/<serial>/command_response        ← replies
/wukong2/<serial>/event
/wukong2/<serial>/command_response_program
/wukong2/<serial>/event_program
/<serial>/onlinestatus                    ← broker events (EMQX)
```

The payload is protobuf:

```
Message {
  field 1 (bytes): header {
      field 1 (varint): command
      field 2 (varint): sequence
      field 3 (varint): timestamp_ms
  }
  field 2 (bytes): body        // each command has its own schema
}
```

Commands found:

| cmd | what | body |
|---|---|---|
| 68 | Wi-Fi status | empty; the reply contains the SSID, version, codes |
| 696 | device info | empty; reply `AlphaMiniDX / android / v1.2.0.1` |
| **319** | **play an action** | `{1: xml name, 2: 0, 3: 0, 4: archive url, 5: md5}` |
| **707** | **movement** | `{1: {1: direction, 2: speed}}` |
| 4001 | "I am here": the phone reports its IP | `{1: "<phone IP>", 2: 43048, 3: 0}` |
| 704 / 705 | user data | `{1: {1: {1: "<user-id>"}}}` |
| 312 / 326 | service requests | they reply with device info packets |

**Checked live from a Mac:**

- `cmd 68` → the robot replied with the Wi-Fi status (`<SSID>`, `v1.2.0.1`);
- `cmd 319` with `dance_0002.xml` → the robot **danced Shaolin Hero**. The phone and the app were closed at the time.

The tool: `tools/robotctl.py` (see section 7). The catalog of all 41 actions is
`tools/actions.json`, taken from the response of `/wukong2-server/action/resource/all`.

Not worked out so far:

- built-in actions (`.ubx`: Nod, Bow, Sit, Scared…) are sent **without url and md5**: for them
  the second field of command `319` is `1` and fields 4–5 are empty (checked on `Scared`);
- a speech synthesis (TTS) command did not appear in MQTT: the app sends "Text Broadcast"
  through Tencent TRTC (`43.130.137.30/liteav`), which is a separate transport;
- the `x-ubt-sign` signature for REST is not worked out, so our own REST requests get 403
  (but this is not needed for control: MQTT works).

## 6. What did not work (so as not to repeat it)

- **Port 8800/8801**: UBTECH's SDK and package service. On this unit they are never
  up, not even after a reboot. ADB used to be turned on through them (`switch_adb`),
  but only on dev units.
- **Turning ADB on from the app**: the function is not in the code.
- **The old app `com.ubttechinc.alpha.mini`** (first Mini): the code is packed with
  ijiami (`assets/ijiami.dat`) and cannot be read statically; it looks for a robot by the names
  `_Mini_/_Dedu_/_Edu_/_Kor_`, while ours advertises itself as `_GLOWK_`, so most likely it will not see it.
- **Android emulator**: its Bluetooth is virtual (rootcanal, MAC `01:00:00:BB:BB:BB`),
  not connected to the Mac's radio, and does not see real devices; besides, the image is 64-bit and the APK
  is 32-bit.
- **blutter (Flutter snapshot analysis)**: does not support 32-bit ARM
  (`assert: Unsupport architecture: EM_ARM`).
- **libmtp on macOS**: cannot claim the MTP interface, the system PTP stack holds it.
- **Commands over BLE on a bound robot**: `{"co":5}`, `{"co":4}`, `{"co":1}` are sent
  (the write is acknowledged), but the robot does not reply. It replies only to the handshake, and even that
  only in a window after a reboot: it replied twice, then went silent until the next reboot.
- **BLE handshake outside the window**: after binding and in the unbound state the robot
  connects and accepts the write, but does not reply to the handshake.
- **REST requests from our own client**: 403, the server requires the `x-ubt-sign` signature,
  whose algorithm is not worked out. Not needed for control, commands go over MQTT.
- **TTS over MQTT**: the robot did not speak the text sent in commands `605`, `312`, `326`.
  "Text Broadcast" in the app goes through Tencent TRTC
  (`43.130.137.30/liteav`), not through MQTT.
- ~~Built-in `.ubx` actions~~: **solved**. They have no `actionUrl`/`md5`, but command
  `319` works if the second field is set to `1` (not `0`) and fields 4–5 are left empty.
  Checked on `Scared`. `robotctl.py` sets this flag by itself when an action has no link.
- **Unbinding the robot**: does not open access, it closes it. The robot leaves Wi-Fi completely
  (no ICMP, no ports), only BLE remains.

## 7. Tools

In `tools/`:

| file | what it does |
|---|---|
| **`robotctl.py`** | **controls the robot over MQTT from any machine: `info`, `actions`, `action "<name>"`, `walk <dir> <speed>`, `cmd <number>`** |
| `actions.json` | catalog of all 41 actions (name, xml, url, md5, duration) from the cloud |
| `blescan.swift` | scans BLE and prints the devices found |
| `bleclient.swift` | connects to the robot, sends the handshake, prints the replies |
| `decode_pklg.py` | parses the HCI log from a sysdiagnose (`.pklg`) and prints the robot's frames |
| `enable_adb.py` | tries to turn ADB on through the 8801 service (useless on this unit) |

Build and run:

```bash
python3 tools/robotctl.py actions                 # list of actions
python3 tools/robotctl.py info                    # Wi-Fi status
python3 tools/robotctl.py action "Little Bounce"  # start an action by name
python3 tools/robotctl.py walk 3 8                # step: 1 left, 2 right, 3 forward, 4 back

swiftc -O tools/blescan.swift -o /tmp/blescan && /tmp/blescan
swiftc -O tools/bleclient.swift -o /tmp/bleclient && /tmp/bleclient
python3 tools/decode_pklg.py <path to bluetoothd-hci-latest.pklg>
```

`robotctl.py` takes its credentials from `~/.robot-session.json` (outside the repository, mode 600).
When the token expires: turn on the mitmproxy proxy in WireGuard mode on the phone,
open the app and take `authorization` and the MQTT parameters from the log again.

How to take a log from an iPhone: the Bluetooth logging profile from
`developer.apple.com/bug-reporting/profiles-and-logs/?name=bluetooth`, then
a sysdiagnose (both volume buttons + the side button, briefly); inside the archive it is
`logs/Bluetooth/bluetoothd-hci-latest.pklg`.

## 8. Public sources and what is in them

| Source | What it gives |
|---|---|
| [悟空2 teardown, eefocus](https://www.eefocus.com/video/2045445.html), [icpdf](https://www.icpdf.com/tech/3384.html) (July 2026) | The full hardware layout: RK3566, RK809-5, LPDDR4, eMMC 32 GB, RTL8822CS (Wi-Fi+BT 5.0), GD32F303 as the motor coprocessor, 14 servos on GD32E230. The photos of the board are useful for finding the UART |
| [ROAD平台](https://road.ubtrobot.com/documentation.html) | UBTECH's official developer platform. It says directly: «目前控制台已适配了悟空机器人», that is, **only the first 悟空** is supported. Contact: `ROAD_Platform@ubtrobot.com` |
| [dev.ubtrobot.com](https://dev.ubtrobot.com/opencenter/sdk/guide) | "UBT developer" registration and app uploads, for Alpha 2 (first generation) |
| [docs.ubtrobot.com/alphamini](https://docs.ubtrobot.com/alphamini/) | The SDK of the first Mini: Android OpenSDK (`mini-outer-sdk.jar`) and the Python SDK. `switch_adb()` and the [picture with the 10 taps](https://docs.ubtrobot.com/alphamini/pic/debug.png) are here too |
| [APKPure: 悟空机器人](https://apkpure.com/wu-kong-ji-qi-ren/com.ubttechinc.alpha.mini) | The app of the first Mini (`com.ubttechinc.alpha.mini`), the code is packed with ijiami |

**What public sources do not have:** a single instruction for "turning on ADB on 悟空2 / AlphaMini 2".
Everything that can be found about ADB is about the first generation and dev units. The official SDK
for the second generation has not been published.

## 9. Where to go next

1. **Catch the control commands offline.** Take the robot out of Wi-Fi range: the app
   is forced to work over BLE (it has an offline mode), press actions, take
   a sysdiagnose. This gives the exact action and movement codes, and it is the safe way.
2. **Trying codes one by one**, `{"co":N}`, over our BLE channel. Fast, but the protocol has
   a reset command: take this risk only knowingly.
3. **A developer request to UBTECH**: the only way to the official SDK/ADB without disassembly.
   Write to `ROAD_Platform@ubtrobot.com` and `ubtdeveloper@ubtrobot.com`: model AlphaMini 2
   (悟空2), serial number `$ROBOT_SERIAL`, a request for dev access / a dev build and an SDK for
   the second generation. The ROAD platform publicly supports only the first 悟空.
4. **UART on the board** (RK3566, usually 3 contacts, 115200 8N1), if it is a shell
   and ADB that is needed, not control. Look on the main board next to the RK3566, not on the motor board
   (that one has the GD32F303). Photos of the board are in the teardown (see section 6).
5. The cloud way (intercepting MQTT) is the most expensive: TLS, certificate pinning is possible.

~~ADB over the air is not in sight on this unit by any of the ways.~~ Out of date, see section 0:
in firmware v1.6.0.3 ADB is turned on by command 308 over MQTT.
