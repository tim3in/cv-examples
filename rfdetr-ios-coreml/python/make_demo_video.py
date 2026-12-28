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

Path("output").mkdir(exist_ok=True)
OUTPUT.parent.mkdir(parents=True, exist_ok=True)

source = download_assets(VideoAssets.VEHICLES, directory="output")
info = sv.VideoInfo.from_video_path(source)
crop_width = info.height * WIDTH // HEIGHT
left = (info.width - crop_width) // 2

clip = sv.VideoInfo(width=WIDTH, height=HEIGHT, fps=info.fps)
with sv.VideoSink(str(OUTPUT), clip, codec="avc1") as sink:
    for frame in sv.get_video_frames_generator(source, end=round(SECONDS * info.fps)):
        middle = Image.fromarray(frame[:, left : left + crop_width])
        sink.write_frame(np.asarray(middle.resize((WIDTH, HEIGHT), Image.Resampling.LANCZOS)))

print(f"Saved {OUTPUT}")
