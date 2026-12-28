#!/usr/bin/env bash
# Opens the project in Xcode and takes screenshots of the window. Runs on a CI Mac with a desktop session.
# Usage: xcode_screenshots.sh <output folder>
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$1"
mkdir -p "$OUT"
XCODE="$(dirname "$(dirname "$(xcode-select -p)")")"
pip install -q pyobjc-framework-ApplicationServices pyobjc-framework-Cocoa pyobjc-framework-Quartz 2>&1 | tail -n 1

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
      set position of w to {0, 30}
      set size of w to {1600, 950}
    end try
  end repeat
  return name of windows
end tell
SCRIPT
}

system_profiler SPDisplaysDataType | grep -i -E "resolution|main" || true
open -a "$XCODE" ios/RFDETRLive.xcodeproj
sleep 60
shot 1-first-launch
osascript -e 'tell application "System Events" to key code 53' 2>&1 || true
sleep 2
resize_window
sleep 5
shot 2-project
python ci/xcode_ui.py select-first-row 2>&1 | tail -n 3
sleep 8
shot 3-project-editor
python ci/xcode_ui.py press "Signing & Capabilities" 2>&1 | tail -n 3
sleep 8
shot 4-signing
python ci/xcode_ui.py dump "$OUT/elements.txt" 2>&1 | tail -n 2
open -a "$XCODE" ios/RFDETRLive/Models/RFDETRNano.mlpackage
sleep 20
shot 5-model
osascript -e 'tell application "Xcode" to quit' 2>&1 || true
sleep 3
git status --short -- ios || true
git diff -- ios > "$OUT/project-changes.diff" || true
ls -la "$OUT"
