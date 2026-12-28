"""Make the still images for the two CI checks from Roboflow sample media.

ci-assets/test_images/*.png           PyTorch against Core ML
ios/RFDETRLive/Demo/selftest-*.png    the Swift app against Python

PNG files are used, so Python and Swift decode exactly the same pixels.
"""

import io
import shutil
from pathlib import Path

import requests
import supervision as sv
from PIL import Image
from supervision.assets import ImageAssets, VideoAssets, download_assets

WORK = Path("ci-assets")
TEST = WORK / "test_images"
DEMO = Path("ios/RFDETRLive/Demo")
TEST.mkdir(parents=True, exist_ok=True)
DEMO.mkdir(parents=True, exist_ok=True)

response = requests.get("https://media.roboflow.com/dog.jpg", timeout=60)
response.raise_for_status()
Image.open(io.BytesIO(response.content)).convert("RGB").save(TEST / "dog.png")
Image.open(download_assets(ImageAssets.PEOPLE_WALKING, directory=WORK)).convert("RGB").save(TEST / "people-walking.png")

# One upright 720 x 1280 frame from each video, like a phone held in portrait.
for asset in (VideoAssets.VEHICLES, VideoAssets.PEOPLE_WALKING, VideoAssets.MARKET_SQUARE,
              VideoAssets.GROCERY_STORE, VideoAssets.SUBWAY):
    path = download_assets(asset, directory=WORK)
    start = round(4 * sv.VideoInfo.from_video_path(path).fps)
    frame = Image.fromarray(next(sv.get_video_frames_generator(path, start=start))[:, :, ::-1])
    width = min(frame.width, frame.height * 9 // 16)
    left = (frame.width - width) // 2
    upright = frame.crop((left, 0, left + width, frame.height)).resize((720, 1280), Image.Resampling.LANCZOS)
    upright.save(TEST / f"frame-{Path(path).stem}.png")

# Whole frames of the highway video, to choose the part that make_demo_video.py keeps.
source = WORK / "vehicles.mp4"
for second in (2, 6, 10):
    frame = Image.fromarray(next(sv.get_video_frames_generator(source, start=second * 25))[:, :, ::-1])
    frame.resize((1600, 900), Image.Resampling.LANCZOS).save(WORK / f"vehicles-{second}s.jpg", quality=85)

shutil.copy(TEST / "dog.png", DEMO / "selftest-1-dog.png")
shutil.copy(TEST / "frame-vehicles.png", DEMO / "selftest-2-vehicles.png")
shutil.copy(TEST / "people-walking.png", DEMO / "selftest-3-people-walking.png")
for folder in (TEST, DEMO):
    for path in sorted(folder.iterdir()):
        print(path, path.stat().st_size)
