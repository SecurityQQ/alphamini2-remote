# AlphaMini 2 remote: control the UBTECH AlphaMini 2 (AI Wukong) from a Mac

Unofficial tools and protocol notes for the **UBTECH AlphaMini 2** humanoid robot. The same robot is sold or written about as **Alpha Mini 2**, **AI Wukong**, **Wukong 2** and **悟空2代**. With a session from your own account, these tools play actions and make the robot walk while the phone app is closed.

This is not a replacement firmware and not an official SDK. It is not affiliated with UBTECH.

## Short answers

| Question | Answer |
|---|---|
| Is there an SDK for the AlphaMini 2? | Yes, an Android one exists: `opensdk-v1.0.6.aar` is in a [public third-party repository](https://github.com/Autodiscovery/alphamini2). I have not found an official public download page. [More](docs/sdk.md) |
| Does the `alphamini` Python package work? | It was made for the first generation. My AlphaMini 2 does not open the port it needs. The bridge here passes on four of its calls. [More](docs/sdk.md) |
| Can I control it without the phone app? | Yes, after one capture of your own session. Commands still go through UBTECH's cloud. [More](docs/control-without-app.md) |
| Can it speak English? | There is an international app, AI WUKONG ROBOT. This repository does not change the robot's language. [More](docs/english.md) |
| Can I connect ChatGPT or another LLM? | Not with this repository alone. An app that runs on the robot can do it. [More](docs/chatgpt-llm.md) |
| Does it work offline, without the cloud? | Not with these tools. [More](docs/offline-privacy.md) |
| Is there custom firmware? | None that I know of. This project leaves the stock firmware as it is. |

中文说明: [悟空2代机器人常见问题](docs/wukong2-zh.md)

## What works

Checked on one robot with firmware v1.2.0.1.

- **Control over MQTT.** `tools/robotctl.py` plays the 41 catalogued actions, walks, and reads Wi-Fi state and device info.
- **SDK bridge.** `tools/sdk_bridge.py` speaks the protocol of the first-generation `alphamini` Python SDK on `localhost:8800`. It forwards `play_action`, `move`, `get_action_list` and `get_version`.
- **Bluetooth handshake.** `tools/bleclient.swift` connects from a Mac and passes the robot's handshake.
- **macOS app.** `App/` and `Core/` are a SwiftUI remote for robots that expose the SDK port. This AlphaMini 2 does not.

## Quick start

You need Python 3, a robot bound to your own account, and a session file. [How control without the app works](docs/control-without-app.md) explains the session.

```bash
git clone https://github.com/SecurityQQ/alphamini2-remote.git
cd alphamini2-remote
cp .env.example .env        # your robot's serial number, MAC and IP
python3 tools/robotctl.py actions
python3 tools/robotctl.py action "Little Bounce"
python3 tools/robotctl.py walk 3 8
```

Put the robot on the floor before it walks.

## AlphaMini or AlphaMini 2?

| | AlphaMini (first generation) | AlphaMini 2 |
|---|---|---|
| Other names | Alpha Mini, Wukong, 悟空 | Alpha Mini 2, AI Wukong, Wukong 2, 悟空2代 |
| SDK | [Python and Android, documented](https://docs.ubtrobot.com/alphamini/) | Android `opensdk`, found in third-party repositories |
| This repository | Python SDK protocol, for the bridge | Main subject |

## Related projects

- [Autodiscovery/alphamini2](https://github.com/Autodiscovery/alphamini2): a showroom robot, with second-generation SDK files and guides
- [cputoaster/chairunner-butler](https://github.com/cputoaster/chairunner-butler): a Gemini Live voice butler for Home Assistant on the AlphaMini 2
- [Tankaishen/wukong_agent](https://github.com/Tankaishen/wukong_agent): an unfinished voice service for 悟空2代

## More

[Protocol notes](PROTOCOL.md) (in Russian) cover hardware, Bluetooth and MQTT. Some of their SDK statements are older than this page.

This is interoperability research on a robot I own. No tokens, accounts or device identifiers are in the repository.
