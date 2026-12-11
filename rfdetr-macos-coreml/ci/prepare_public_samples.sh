#!/usr/bin/env bash
# Public sample images for a smoke test with the COCO-pretrained RF-DETR Small model.
# The workflow uses them when the ROBOFLOW_API_KEY secret is not set, so the app can still be built,
# run and compared with Python. PNG copies are used so Python and Swift decode exactly the same pixels.
set -euo pipefail
cd "$(dirname "$0")/.."

RAW=ci-assets/raw
TEST=ci-assets/test_images
APP=macos/PCBInspector/SelfTest
mkdir -p "$RAW" "$TEST" "$APP"

MEDIA=https://media.roboflow.com
curl -fsSL "$MEDIA/dog.jpg" -o "$RAW/dog.jpg"
curl -fsSL "$MEDIA/supervision/image-examples/people-walking.jpg" -o "$RAW/people-walking.jpg"
for video in vehicles grocery-store; do
  curl -fsSL "$MEDIA/supervision/video-examples/$video.mp4" -o "$RAW/$video.mp4"
  ffmpeg -loglevel error -y -ss 4 -i "$RAW/$video.mp4" -frames:v 1 "$RAW/$video.png"
done

INDEX=1
for source in "$RAW/dog.jpg" "$RAW/people-walking.jpg" "$RAW/vehicles.png" "$RAW/grocery-store.png"; do
  NAME="$(printf 'test-%03d.png' "$INDEX")"
  ffmpeg -loglevel error -y -i "$source" -frames:v 1 -pix_fmt rgb24 "$TEST/$NAME"
  cp "$TEST/$NAME" "$APP/$(printf 'board-%02d.png' "$INDEX")"
  echo "$NAME and board-$(printf '%02d' "$INDEX").png <- $(basename "$source")"
  INDEX=$((INDEX + 1))
done
ls -la "$TEST" "$APP"
