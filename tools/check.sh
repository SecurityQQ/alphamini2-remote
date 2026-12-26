#!/bin/bash
# Checks the connection code against the stand-in robot.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); port=18800
python3 -u tools/fake_robot.py --port $port --delay 0.1 > "$work/robot.log" & robot=$!
trap 'kill $robot; rm -rf "$work"' EXIT
swiftc -swift-version 5 Core/Wire.swift Core/Command.swift Core/RobotLink.swift Tests/main.swift -o "$work/check"
"$work/check" $port
echo "--- what the robot received"; cat "$work/robot.log"
