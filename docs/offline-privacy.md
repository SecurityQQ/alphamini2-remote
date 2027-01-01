# Does the AlphaMini 2 work offline or without UBTECH's cloud?

**Not with the tools in this repository.** Their commands go through UBTECH's MQTT server, so the robot has to be online and bound to an account. The network scan of the tested robot found no usable local API.

## What this project does with your data

- The tools send commands to UBTECH's server with your own session. They send nothing to the author.
- The session stays in `~/.robot-session.json` on your computer, and the serial number in `.env`. Git ignores `.env`.

## What is not known

I have not measured what the stock software sends from the camera or microphone, so this page makes no promise about that. Read the privacy policy in your app. To keep the robot off the internet, block it in your router; functions that need the cloud will stop.
