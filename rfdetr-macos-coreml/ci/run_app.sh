#!/usr/bin/env bash
# Runs PCB Inspector on this Mac in CI mode and captures its window after each inspected board.
# Usage: run_app.sh <path to PCBInspector.app> <output folder> [compute units]
set -uo pipefail

APP="$1"
OUT="$2"
UNITS="${3:-cpuAndGPU}"
BUNDLE_ID=com.roboflow.examples.PCBInspector
mkdir -p "$OUT/screenshots" "$OUT/app-files" "$OUT/diagnostics"

# One app at a time, and a fresh self-test log for this run. The sandboxed app keeps its files in its
# container, and the self-test writes to PCBInspector-selftest, apart from the normal inspection log.
# KEEP_LOG=1 keeps the self-test log and the evidence images of the run before, to test that the app
# adds its rows to an existing log; only the CI files of the run before are removed.
pkill -x PCBInspector 2>/dev/null && sleep 2
SELFTEST_DOCS="$HOME/Library/Containers/$BUNDLE_ID/Data/Documents/PCBInspector-selftest"
if [ "${KEEP_LOG:-0}" = "1" ]; then
  rm -rf "$SELFTEST_DOCS/ci"
else
  rm -rf "$SELFTEST_DOCS"
fi

# Screen capture works before the app starts? This also shows what is on the screen.
screencapture -x "$OUT/diagnostics/screen-before.png" 2> "$OUT/diagnostics/screen-before.txt" \
  && echo "screen capture works" || echo "screen capture failed: $(cat "$OUT/diagnostics/screen-before.txt")"

APP_PID=""
alive() {
  [ -n "$APP_PID" ] && ps -o stat= -p "$APP_PID" 2>/dev/null | grep -qv '^Z'
}

diagnose() {
  local tag="$1"
  {
    echo "== ps"
    ps -o pid,stat,etime,command -p "$APP_PID" 2>&1
    pgrep -fl PCBInspector 2>&1
  } > "$OUT/diagnostics/$tag-ps.txt"
  if alive; then sample "$APP_PID" 2 -file "$OUT/diagnostics/$tag-sample.txt" > /dev/null 2>&1; fi
  screencapture -x "$OUT/diagnostics/$tag-screen.png" 2>/dev/null
  sudo log show --last 5m --style compact \
    --predicate 'process == "PCBInspector" OR eventMessage CONTAINS[c] "PCBInspector" OR eventMessage CONTAINS[c] "com.roboflow.examples"' \
    2>/dev/null | tail -n 400 > "$OUT/diagnostics/$tag-log.txt"
  cp "$HOME"/Library/Logs/DiagnosticReports/PCBInspector* "$OUT/diagnostics/" 2>/dev/null
  echo "diagnostics saved for $tag"
}

# Waits for the app to print the folder it writes its CI files to.
wait_for_ci_folder() {
  local seconds="$1"
  for _ in $(seq 1 "$seconds"); do
    CI="$(sed -n 's/^\[PCBInspector\] ci-folder //p' "$OUT/app-stdout.txt" 2>/dev/null | head -n 1)"
    [ -n "$CI" ] && return 0
    alive || return 1
    sleep 1
  done
  return 1
}

CI=""
# 1. Start the executable directly, so its output goes straight to the log files.
"$APP/Contents/MacOS/PCBInspector" -selftest YES -screenshots YES -computeUnits "$UNITS" -NSTreatUnknownArgumentsAsOpen NO \
  > "$OUT/app-stdout.txt" 2> "$OUT/app-stderr.txt" &
APP_PID=$!
echo "app started directly, pid $APP_PID"
if ! wait_for_ci_folder 60; then
  echo "no CI folder after a direct start"
  diagnose direct
  if alive; then kill "$APP_PID"; sleep 2; else wait "$APP_PID"; echo "app exit status $?"; fi
  cp "$OUT/app-stdout.txt" "$OUT/diagnostics/direct-stdout.txt"
  cp "$OUT/app-stderr.txt" "$OUT/diagnostics/direct-stderr.txt"

  # 2. Start it the normal way, through Launch Services.
  open -n "$APP" --stdout "$OUT/app-stdout.txt" --stderr "$OUT/app-stderr.txt" \
    --args -selftest YES -screenshots YES -computeUnits "$UNITS" -NSTreatUnknownArgumentsAsOpen NO
  sleep 3
  APP_PID="$(pgrep -n -f "$APP/Contents/MacOS/PCBInspector")"
  echo "app started with open, pid $APP_PID"
  if ! wait_for_ci_folder 90; then
    echo "no CI folder after open either"
    diagnose open
    cat "$OUT/app-stdout.txt" "$OUT/app-stderr.txt"
    alive && kill "$APP_PID"
    exit 1
  fi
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
  # The window alone, without its shadow, and the whole screen as a second view.
  screencapture -x -o -l "$WINDOW_ID" "$OUT/screenshots/$NAME-window.png" 2>> "$OUT/screencapture.txt" \
    || echo "$NAME: window capture failed" >> "$OUT/screencapture.txt"
  screencapture -x "$OUT/screenshots/$NAME-screen.png" 2>> "$OUT/screencapture.txt" \
    || echo "$NAME: screen capture failed" >> "$OUT/screencapture.txt"
  echo "$NAME: $(tr -d '\n' < "$READY")"
  touch "$CI/$NAME.captured"
  STEP=$((STEP + 1))
done

for _ in $(seq 1 60); do
  [ -e "$CI/done.json" ] && break
  alive || break
  sleep 1
done
[ -e "$CI/done.json" ] || diagnose demo
# The app quits by itself a few seconds after done.json, and writes its coverage data, if any, as it exits.
for _ in $(seq 1 20); do
  alive || break
  sleep 1
done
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
