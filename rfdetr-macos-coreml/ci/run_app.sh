#!/usr/bin/env bash
# Runs PCB Inspector on this Mac in CI mode and captures its window after each inspected board.
# Usage: run_app.sh <path to PCBInspector.app> <output folder> [compute units]
set -uo pipefail

APP="$1"
OUT="$2"
UNITS="${3:-cpuAndGPU}"
mkdir -p "$OUT/screenshots" "$OUT/app-files"

# A fresh log for this run. The sandboxed app keeps its files in its container.
rm -rf "$HOME/Library/Containers/com.roboflow.examples.PCBInspector/Data/Documents/PCBInspector"

"$APP/Contents/MacOS/PCBInspector" -selftest -computeUnits "$UNITS" \
  > "$OUT/app-stdout.txt" 2> "$OUT/app-stderr.txt" &
APP_PID=$!
echo "app started, pid $APP_PID"

alive() { kill -0 "$APP_PID" 2>/dev/null; }

# The app prints the folder it writes its CI files to.
CI=""
for _ in $(seq 1 120); do
  CI="$(sed -n 's/^\[PCBInspector\] ci-folder //p' "$OUT/app-stdout.txt" | head -n 1)"
  [ -n "$CI" ] && break
  alive || break
  sleep 1
done
if [ -z "$CI" ]; then
  echo "the app did not report its CI folder"
  cat "$OUT/app-stdout.txt" "$OUT/app-stderr.txt"
  exit 1
fi
echo "CI folder: $CI"

WINDOW_ID=""
STEP=1
while true; do
  READY="$CI/$(printf 'step-%02d' "$STEP").ready"
  for _ in $(seq 1 600); do
    [ -e "$READY" ] || [ -e "$CI/done.json" ] && break
    alive || break
    sleep 1
  done
  [ -e "$READY" ] || break

  if [ -z "$WINDOW_ID" ] && [ -e "$CI/window.json" ]; then
    WINDOW_ID="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["windowNumber"])' "$CI/window.json")"
    echo "window id $WINDOW_ID"
  fi
  NAME="$(printf 'step-%02d' "$STEP")"
  # The window alone, without its shadow. The whole screen as a second view.
  screencapture -x -o -l "$WINDOW_ID" "$OUT/screenshots/$NAME-window.png" 2>> "$OUT/screencapture.txt" \
    || echo "$NAME: window capture failed" >> "$OUT/screencapture.txt"
  screencapture -x "$OUT/screenshots/$NAME-screen.png" 2>> "$OUT/screencapture.txt" \
    || echo "$NAME: screen capture failed" >> "$OUT/screencapture.txt"
  echo "$NAME: $(cat "$READY")" | tr -d '\n'; echo
  touch "$CI/$NAME.captured"
  STEP=$((STEP + 1))
done

for _ in $(seq 1 60); do
  [ -e "$CI/done.json" ] && break
  alive || break
  sleep 1
done
sleep 2
alive && kill "$APP_PID"

# Keep everything the app wrote: CI reports, the inspection log and the evidence images.
DOCS="$(dirname "$CI")"
cp -R "$CI/." "$OUT/app-files/" 2>/dev/null || true
cp "$DOCS/inspection-log.csv" "$OUT/" 2>/dev/null || true
cp -R "$DOCS/evidence" "$OUT/" 2>/dev/null || true
ls -la "$OUT" "$OUT/screenshots" "$OUT/app-files" "$OUT/evidence" 2>/dev/null
echo "----- app stdout"
cat "$OUT/app-stdout.txt"
echo "----- app stderr (last 40 lines)"
tail -n 40 "$OUT/app-stderr.txt"
[ -e "$CI/done.json" ]
