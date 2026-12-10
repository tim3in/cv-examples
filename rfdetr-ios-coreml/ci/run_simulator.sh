#!/usr/bin/env bash
# Installs the app in an iPhone simulator, runs the self-test, then records the live demo.
# Usage: run_simulator.sh <simulator UDID> <path to RFDETRLive.app> <output folder>
set -euo pipefail

UDID="$1"
APP="$2"
OUT="$3"
BUNDLE_ID=com.roboflow.examples.RFDETRLive
mkdir -p "$OUT/screenshots"

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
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
xcrun simctl io "$UDID" screenshot "$OUT/screenshots/selftest.png"
xcrun simctl terminate "$UDID" "$BUNDLE_ID" || true

# 2. Live demo on the sample video.
xcrun simctl launch --terminate-running-process \
  --stdout="$OUT/demo-stdout.txt" --stderr="$OUT/demo-stderr.txt" "$UDID" "$BUNDLE_ID"
sleep 30
xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/demo-recording.mp4" &
RECORDER=$!
sleep 15
kill -INT "$RECORDER"
wait "$RECORDER" || true
for shot in 1 2 3 4 5 6; do
  xcrun simctl io "$UDID" screenshot "$OUT/screenshots/demo-$shot.png"
  sleep 2.5
done
xcrun simctl terminate "$UDID" "$BUNDLE_ID" || true
ls -la "$OUT" "$OUT/screenshots"
