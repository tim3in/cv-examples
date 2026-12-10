#!/usr/bin/env bash
# Installs the app in an iPhone simulator, runs the self-test, then captures the live demo as screenshots.
# Usage: run_simulator.sh <simulator UDID> <path to RFDETRLive.app> <output folder>
set -euo pipefail

UDID="$1"
APP="$2"
OUT="$3"
BUNDLE_ID=com.roboflow.examples.RFDETRLive
mkdir -p "$OUT/screenshots"

# Runs a command with a time limit in seconds, so one stuck simctl call cannot hang the job.
limit() {
  local seconds="$1"
  shift
  perl -e 'alarm shift; exec @ARGV' "$seconds" "$@"
}

xcrun simctl boot "$UDID" 2>/dev/null || true
limit 600 xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl status_bar "$UDID" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl install "$UDID" "$APP"
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data)"

# 1. Self-test on the bundled PNG images. The app writes Documents/selftest.json.
rm -f "$DATA/Documents/selftest.json"
xcrun simctl launch --terminate-running-process \
  --stdout="$OUT/selftest-stdout.txt" --stderr="$OUT/selftest-stderr.txt" "$UDID" "$BUNDLE_ID" -selftest
for _ in $(seq 1 180); do
  [ -f "$DATA/Documents/selftest.json" ] && break
  sleep 1
done
cp "$DATA/Documents/selftest.json" "$OUT/selftest-swift.json"
sleep 3
limit 60 xcrun simctl io "$UDID" screenshot "$OUT/screenshots/selftest.png"
xcrun simctl terminate "$UDID" "$BUNDLE_ID" || true

# 2. Live demo on the sample video, captured as a sequence of screenshots.
xcrun simctl launch --terminate-running-process \
  --stdout="$OUT/demo-stdout.txt" --stderr="$OUT/demo-stderr.txt" "$UDID" "$BUNDLE_ID"
sleep 30
for shot in $(seq -w 1 24); do
  limit 60 xcrun simctl io "$UDID" screenshot "$OUT/screenshots/demo-$shot.png" > /dev/null || true
  sleep 0.5
done
xcrun simctl terminate "$UDID" "$BUNDLE_ID" || true
# Free the memory the Simulator holds before the Python comparison runs.
xcrun simctl shutdown "$UDID" || true
ls -la "$OUT" "$OUT/screenshots"
