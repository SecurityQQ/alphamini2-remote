# Is there an SDK for the UBTECH AlphaMini 2?

**Yes, an Android SDK for the AlphaMini 2 (AI Wukong, Wukong 2, 悟空2代) exists.** The file `opensdk-v1.0.6.aar`, a demo app and API notes are in the public repository [Autodiscovery/alphamini2](https://github.com/Autodiscovery/alphamini2). I have not found an official public download page, and I have not tested that SDK. Check the rights to its files before you redistribute them.

Its notes describe interfaces for eye expressions, lights, servos, system events, audio playback, speech and the presence sensor.

## Does the alphamini Python SDK work with the AlphaMini 2?

Not directly on the robot tested here. The [`alphamini` package](https://pypi.org/project/alphamini/) was made for the first generation and needs port 8800, which this AlphaMini 2 keeps closed.

`tools/sdk_bridge.py` listens on that port on your computer and passes on four calls: `play_action`, `move`, `get_action_list` and `get_version`. Speech, camera and microphone calls are not supported.

## Which one should I use?

- Python, to play actions and walk: [this repository](../README.md).
- An Android app on the robot: the `opensdk` files above.
- First-generation AlphaMini: [UBTECH's documentation](https://docs.ubtrobot.com/alphamini/).
