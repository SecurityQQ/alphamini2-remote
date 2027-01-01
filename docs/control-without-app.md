# How to control the AlphaMini 2 without the official app

**`tools/robotctl.py` controls the AlphaMini 2 (AI Wukong, Wukong 2) from a computer while the phone app is closed.** It was checked on one robot with firmware v1.2.0.1. You still need the app once, to bind the robot to your account, and the robot must be online.

## What you can do

```bash
python3 tools/robotctl.py info                    # Wi-Fi state and version
python3 tools/robotctl.py actions                 # list of actions
python3 tools/robotctl.py action "Little Bounce"  # play one
python3 tools/robotctl.py walk 3 8                # 1 left, 2 right, 3 forward, 4 back; then speed
```

## What you need

- Your own robot, bound to your own account.
- A session captured from your own app, in `~/.robot-session.json`. The notes at the top of `tools/robotctl.py` show its format. Keep this file private: it gives access to your robot.

When the session expires, it has to be captured again.

## The app asks for a Chinese phone number

The international Android app, AI WUKONG ROBOT 1.2.2, has sign-in by email, Google and Apple. If your app accepts only a Chinese number, check whether you have the app for mainland China. I have not tested whether a robot bought in China can be bound in the international app.

## Is this local control?

No. Commands travel through UBTECH's MQTT server. See [offline use and privacy](offline-privacy.md).
