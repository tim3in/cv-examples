"""Make the sample clip that the app plays in the iOS Simulator, which has no camera.

Run from the rfdetr-ios-coreml folder:

    python python/make_demo_video.py

The clip is a 12 second cut of the highway video in the supervision sample assets.
"""

from pathlib import Path

import numpy as np
import supervision as sv
from PIL import Image
from supervision.assets import VideoAssets, download_assets

OUTPUT = Path("ios/RFDETRLive/Demo/demo.mp4")
WIDTH, HEIGHT = 720, 1280  # the shape of an upright phone frame
SECONDS = 12
# The part of the 3840 x 2160 video with the lanes closest to the camera, in the same 9:16 shape.
LEFT, TOP, CROP_WIDTH, CROP_HEIGHT = 700, 540, 911, 1620

Path("output").mkdir(exist_ok=True)
OUTPUT.parent.mkdir(parents=True, exist_ok=True)

source = download_assets(VideoAssets.VEHICLES, directory="output")
fps = sv.VideoInfo.from_video_path(source).fps

clip = sv.VideoInfo(width=WIDTH, height=HEIGHT, fps=fps)
with sv.VideoSink(str(OUTPUT), clip, codec="avc1") as sink:
    for frame in sv.get_video_frames_generator(source, end=round(SECONDS * fps)):
        part = Image.fromarray(frame[TOP : TOP + CROP_HEIGHT, LEFT : LEFT + CROP_WIDTH])
        sink.write_frame(np.asarray(part.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS)))

print(f"Saved {OUTPUT}")
