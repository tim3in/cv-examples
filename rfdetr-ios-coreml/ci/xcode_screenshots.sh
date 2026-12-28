#!/usr/bin/env bash
# Opens the project in Xcode and takes screenshots of the window. Runs on a CI Mac with a desktop session.
# Usage: xcode_screenshots.sh <output folder>
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$1"
mkdir -p "$OUT"
XCODE="$(dirname "$(dirname "$(xcode-select -p)")")"

resize_front_window() {
  osascript <<'SCRIPT' 2>&1 || true
tell application "Xcode" to activate
delay 1
tell application "System Events" to tell process "Xcode"
  set frontmost to true
  repeat with w in windows
    try
      set position of w to {0, 30}
      set size of w to {1700, 1000}
    end try
  end repeat
  return name of windows
end tell
SCRIPT
}

system_profiler SPDisplaysDataType | grep -i -E "resolution|main" || true
defaults write com.apple.dt.Xcode IDEPackageSupportUseBuiltinSCM -bool YES
defaults write com.apple.dt.Xcode XcodeCloudUpsellPromptEnabled -bool NO
open -a "$XCODE" ios/RFDETRLive.xcodeproj
sleep 75
screencapture -x "$OUT/xcode-1-first-launch.png"
osascript -e 'tell application "System Events" to key code 53' 2>&1 || true
sleep 2
resize_front_window
sleep 5
screencapture -x "$OUT/xcode-2-project.png"
open -a "$XCODE" ios/RFDETRLive/Models/RFDETRNano.mlpackage
sleep 25
resize_front_window
sleep 5
screencapture -x "$OUT/xcode-3-model.png"
open -a "$XCODE" ios/RFDETRLive/RFDETRDetector.swift
sleep 15
screencapture -x "$OUT/xcode-4-code.png"
osascript -e 'tell application "Xcode" to quit' 2>&1 || true
sleep 3
git diff --stat -- ios || true
git diff -- ios/RFDETRLive.xcodeproj > "$OUT/project-changes.diff" || true
ls -la "$OUT"
