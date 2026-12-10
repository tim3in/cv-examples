#!/usr/bin/env bash
# Downloads Roboflow sample media and builds:
#   ci-assets/test_images/*.png          images for the PyTorch vs Core ML check
#   ios/RFDETRLive/Demo/demo.mp4          the video the app plays in the iOS Simulator
#   ios/RFDETRLive/Demo/selftest-*.png    images for the Swift vs Python check
# PNG copies are used everywhere so Python and Swift decode exactly the same pixels.
set -euo pipefail
cd "$(dirname "$0")/.."

DEMO_VIDEO="${DEMO_VIDEO:-vehicles}"
RAW=ci-assets/raw
TEST=ci-assets/test_images
DEMO=ios/RFDETRLive/Demo
mkdir -p "$RAW" "$TEST" "$DEMO"

MEDIA=https://media.roboflow.com
VIDEOS="vehicles people-walking market-square grocery-store subway"

curl -fsSL "$MEDIA/dog.jpg" -o "$RAW/dog.jpg"
curl -fsSL "$MEDIA/supervision/image-examples/people-walking.jpg" -o "$RAW/people-walking.jpg"
for video in $VIDEOS; do
  curl -fsSL "$MEDIA/supervision/video-examples/$video.mp4" -o "$RAW/$video.mp4"
done

for image in dog people-walking; do
  ffmpeg -loglevel error -y -i "$RAW/$image.jpg" -frames:v 1 -pix_fmt rgb24 "$TEST/$image.png"
done

# One upright 9:16 frame from the center of each video, the view of a phone held in portrait.
PORTRAIT="crop=trunc(ih*9/16/2)*2:ih,scale=720:1280"
echo "video,width,height,frame_rate,duration_s"
for video in $VIDEOS; do
  ffprobe -v error -select_streams v:0 -show_entries stream=width,height,r_frame_rate,duration \
    -of csv=p=0 "$RAW/$video.mp4" | sed "s/^/$video,/"
  ffmpeg -loglevel error -y -ss 4 -i "$RAW/$video.mp4" -frames:v 1 -vf "$PORTRAIT" -pix_fmt rgb24 \
    "$TEST/frame-$video.png"
done

# 20 seconds of the chosen video for the Simulator, 720 x 1280 at 30 FPS.
ffmpeg -loglevel error -y -i "$RAW/$DEMO_VIDEO.mp4" -t 20 -vf "$PORTRAIT,fps=30" \
  -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -an -movflags +faststart "$DEMO/demo.mp4"

cp "$TEST/dog.png" "$DEMO/selftest-1-dog.png"
cp "$TEST/frame-$DEMO_VIDEO.png" "$DEMO/selftest-2-$DEMO_VIDEO.png"
cp "$TEST/people-walking.png" "$DEMO/selftest-3-people-walking.png"

ls -la "$TEST" "$DEMO"
