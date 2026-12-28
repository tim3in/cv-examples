#!/usr/bin/env bash
# Opens the project in Xcode and takes screenshots. Runs on a CI Mac with a desktop session.
# Usage: xcode_screenshots.sh <output folder>
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$1"
mkdir -p "$OUT"
XCODE="$(dirname "$(dirname "$(xcode-select -p)")")"

shot() {
  screencapture -x -t jpg "$OUT/$1.jpg"
}

resize_window() {
  osascript <<'SCRIPT' 2>&1 || true
tell application "Xcode" to activate
delay 1
tell application "System Events" to tell process "Xcode"
  set frontmost to true
  repeat with w in windows
    try
      set position of w to {40, 40}
      set size of w to {1440, 860}
    end try
  end repeat
  return name of windows
end tell
SCRIPT
}

python ci/xcode_ui.py display
sleep 3
open -a "$XCODE" ios/RFDETRLive.xcodeproj
sleep 45
shot 1-first-launch
python ci/xcode_ui.py dismiss
sleep 5
shot 2-after-first-launch
open -a "$XCODE" ios/RFDETRLive.xcodeproj
sleep 30
python ci/xcode_ui.py dismiss
resize_window
sleep 5
shot 3-project
python ci/xcode_ui.py dump "$OUT/elements-1.txt"
python ci/xcode_ui.py click-project
sleep 10
shot 4-project-editor
python ci/xcode_ui.py click "Signing & Capabilities"
sleep 8
shot 5-signing
python ci/xcode_ui.py dump "$OUT/elements-2.txt"
open -a "$XCODE" ios/RFDETRLive/CameraSource.swift
sleep 12
shot 6-code
osascript -e 'tell application "Xcode" to quit' 2>&1 || true
ls -la "$OUT"
