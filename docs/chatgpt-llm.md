# How to connect ChatGPT or another LLM to the AlphaMini 2

**Live conversation needs an app on the robot, because this repository does not pass on sound from its microphone.** `tools/robotctl.py` can only play actions and walk, so an LLM on your computer could use it for movement, not for speech.

## Options

| Way | Conversation | State |
|---|---|---|
| An Android app on the robot that uses `opensdk` | Yes | [chairunner-butler](https://github.com/cputoaster/chairunner-butler) does this with Gemini Live and Home Assistant. I have not tested it |
| An LLM on your computer that calls `robotctl.py` | Movement only | Needs your own code |
| The `alphamini` Python SDK with an LLM | Made for the first generation | See [SDK](sdk.md) |

The same parts are needed for OpenAI, Gemini or a local model: microphone sound, a model, a voice, and actions.
