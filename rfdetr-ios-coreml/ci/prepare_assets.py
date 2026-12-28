"""Make the still images for the two CI checks from Roboflow sample media. Run make_demo_video.py first.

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


def frame_at(video: str | Path, seconds: float) -> Image.Image:
    start = round(seconds * sv.VideoInfo.from_video_path(str(video)).fps)
    return Image.fromarray(next(sv.get_video_frames_generator(str(video), start=start))[:, :, ::-1])


response = requests.get("https://media.roboflow.com/dog.jpg", timeout=60)
response.raise_for_status()
Image.open(io.BytesIO(response.content)).convert("RGB").save(TEST / "dog.png")
Image.open(download_assets(ImageAssets.PEOPLE_WALKING, directory=WORK)).convert("RGB").save(TEST / "people-walking.png")
frame_at(DEMO / "demo.mp4", 3).save(TEST / "frame-vehicles.png")

# One upright 720 x 1280 frame from each video, like a phone held in portrait.
for asset in (VideoAssets.PEOPLE_WALKING, VideoAssets.MARKET_SQUARE, VideoAssets.GROCERY_STORE, VideoAssets.SUBWAY):
    path = download_assets(asset, directory=WORK)
    frame = frame_at(path, 4)
    width = min(frame.width, frame.height * 9 // 16)
    left = (frame.width - width) // 2
    upright = frame.crop((left, 0, left + width, frame.height)).resize((720, 1280), Image.Resampling.LANCZOS)
    upright.save(TEST / f"frame-{Path(path).stem}.png")

shutil.copy(TEST / "dog.png", DEMO / "selftest-1-dog.png")
shutil.copy(TEST / "frame-vehicles.png", DEMO / "selftest-2-vehicles.png")
shutil.copy(TEST / "people-walking.png", DEMO / "selftest-3-people-walking.png")
for folder in (TEST, DEMO):
    for path in sorted(folder.iterdir()):
        print(path, path.stat().st_size)
