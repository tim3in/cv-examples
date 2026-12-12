"""Prepare the test images from a Roboflow dataset export in COCO format.

- Summarizes every split: image count, image sizes and objects per class.
- Converts every test image to an RGB PNG in --test-dir, so Python and Swift decode the same pixels.
- Writes the ground truth boxes of those images to --test-dir/ground_truth.json.
- Writes the category IDs and names of the export, the class IDs the model predicts, to --test-dir/class_map.json.
- Copies --app-count test images that cover every class into the app's SelfTest folder.
- Writes a 1280 x 720 H.264 video of three of those boards passing under a camera, for the app's video test,
  with inspection-line.json, which says when each board stands still. The boards move at 30 frames per second
  and stand still at 2, so the test covers both a late frame and an early one.

Usage (from the rfdetr-macos-coreml folder):
    python python/prepare_test_images.py --dataset roboflow-assets/dataset --test-dir ci-assets/test_images \
        --app-dir macos/PCBInspector/SelfTest --app-count 8
"""

from __future__ import annotations

import argparse
import json
from collections import Counter
from fractions import Fraction
from pathlib import Path

import av
from av.video.reformatter import ColorPrimaries, ColorRange, ColorTrc, Colorspace
from PIL import Image


def load_split(folder: Path) -> tuple[dict, dict[int, str]]:
    coco = json.loads((folder / "_annotations.coco.json").read_text())
    used = {annotation["category_id"] for annotation in coco["annotations"]}
    # Roboflow adds the project's group name as an extra category that no box uses.
    categories = {c["id"]: c["name"] for c in coco["categories"] if c["id"] in used}
    images = {}
    for image in coco["images"]:
        images[image["id"]] = {"file": image["file_name"], "width": image["width"], "height": image["height"], "objects": []}
    for annotation in coco["annotations"]:
        x, y, w, h = annotation["bbox"]
        images[annotation["image_id"]]["objects"].append(
            {"class_name": categories[annotation["category_id"]], "box": [x, y, x + w, y + h]})
    return images, categories


def summarize(name: str, images: dict) -> None:
    sizes = Counter(f"{i['width']}x{i['height']}" for i in images.values())
    classes = Counter(o["class_name"] for i in images.values() for o in i["objects"])
    per_image = [len(i["objects"]) for i in images.values()]
    print(f"{name}: {len(images)} images, sizes {dict(sizes.most_common(5))}")
    print(f"  objects {sum(per_image)} ({dict(sorted(classes.items()))}), "
          f"per image min {min(per_image, default=0)} max {max(per_image, default=0)}")


def pick_for_app(images: list[dict], count: int) -> list[dict]:
    """Images that show every class at least twice, then the ones with the most defects."""
    need = Counter()
    for image in images:
        for name in {o["class_name"] for o in image["objects"]}:
            need[name] = 2
    chosen: list[dict] = []
    ranked = sorted(images, key=lambda i: (-len({o["class_name"] for o in i["objects"]}), i["file"]))
    for image in ranked:
        names = {o["class_name"] for o in image["objects"]}
        if any(need[n] > 0 for n in names):
            chosen.append(image)
            for n in names:
                need[n] -= 1
        if len(chosen) == count:
            break
    for image in sorted(images, key=lambda i: (-len(i["objects"]), i["file"])):
        if len(chosen) == count:
            break
        if image not in chosen:
            chosen.append(image)
    return sorted(chosen, key=lambda i: i["file"])


VIDEO_SIZE = (1280, 720)
VIDEO_FPS = 30
BENCH_COLOR = (54, 58, 66)


def smoothstep(p: float) -> float:
    return p * p * (3 - 2 * p)


def conveyor_timeline(count: int, fps: int, still_fps: int = 2, hold: float = 5.0, move: float = 1.0,
                      gap: float = 0.5):
    """Every video frame as (time in 1/fps steps, board index or None for an empty bench, x of the board).

    Each board slides into the centered square of the frame at `fps`, stands still for `hold` seconds at
    `still_fps`, and slides out, as on a conveyor under a camera. The two frame rates let the app's test
    skip late frames while a board moves and wait for early frames while it stands still.
    Returns the frames, the still window of each board in seconds, and the length of the video.
    """
    width, height = VIDEO_SIZE
    side = min(width, height)
    rest = (width - side) // 2
    steps = round(move * fps)
    frames: list[tuple[int, int | None, int]] = []
    tick = 0

    def add(index: int | None, x: int, ticks: int = 1) -> None:
        nonlocal tick
        frames.append((tick, index, x))
        tick += ticks

    for _ in range(round(gap * fps)):
        add(None, 0)
    still = []
    for index in range(count):
        for i in range(1, steps + 1):
            add(index, round(-side + (rest + side) * smoothstep(i / steps)))
        start = tick
        for _ in range(round(hold * still_fps)):
            add(index, rest, fps // still_fps)
        still.append([round(start / fps, 3), round(tick / fps, 3)])
        for i in range(1, steps + 1):
            add(index, round(rest + (width - rest) * smoothstep(i / steps)))
    for _ in range(round(gap * fps)):
        add(None, 0)
    return frames, still, round(tick / fps, 3)


def write_video(boards: list[Path], target: Path, fps: int = VIDEO_FPS) -> dict:
    """Writes an H.264 MP4 of the boards passing under a camera and returns when each board stands still."""
    width, height = VIDEO_SIZE
    side = min(width, height)
    images = [Image.open(board).convert("RGB").resize((side, side), Image.BILINEAR) for board in boards]
    frames, still, seconds = conveyor_timeline(len(images), fps)
    with av.open(str(target), mode="w", options={"movflags": "+faststart"}) as container:
        stream = container.add_stream("libx264", rate=fps)
        stream.width, stream.height, stream.pix_fmt = width, height, "yuv420p"
        stream.options = {"crf": "18", "preset": "medium"}
        # HD video uses BT.709. These tags tell the decoder, here AVFoundation, which color matrix to use.
        stream.codec_context.color_primaries = ColorPrimaries.BT709
        stream.codec_context.color_trc = ColorTrc.BT709
        stream.codec_context.colorspace = Colorspace.ITU709
        stream.codec_context.color_range = ColorRange.MPEG
        for tick, index, x in frames:
            frame = Image.new("RGB", VIDEO_SIZE, BENCH_COLOR)
            if index is not None:
                frame.paste(images[index], (x, (height - side) // 2))
            yuv = av.VideoFrame.from_image(frame).reformat(format="yuv420p", dst_colorspace=Colorspace.ITU709)
            yuv.pts = tick
            yuv.time_base = Fraction(1, fps)
            container.mux(stream.encode(yuv))
        container.mux(stream.encode())
    return {
        "fps": fps,
        "still_fps": 2,
        "size": [width, height],
        "frames": len(frames),
        "seconds": seconds,
        "boards": [{"board": board.name, "still": window} for board, window in zip(boards, still)],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--test-dir", type=Path, required=True)
    parser.add_argument("--app-dir", type=Path, required=True)
    parser.add_argument("--app-count", type=int, default=8)
    args = parser.parse_args()
    args.test_dir.mkdir(parents=True, exist_ok=True)
    args.app_dir.mkdir(parents=True, exist_ok=True)

    test_images: dict = {}
    class_map: dict[int, str] = {}
    for split in ("train", "valid", "test"):
        folder = args.dataset / split
        if not (folder / "_annotations.coco.json").exists():
            print(f"{split}: not in the export")
            continue
        images, categories = load_split(folder)
        class_map.update(categories)
        summarize(split, images)
        if split == "test":
            print(f"  categories used by boxes: {categories}")
            test_images = images
            test_folder = folder

    ground_truth = {}
    records = []
    for index, image in enumerate(sorted(test_images.values(), key=lambda i: i["file"]), start=1):
        png_name = f"test-{index:03d}.png"
        Image.open(test_folder / image["file"]).convert("RGB").save(args.test_dir / png_name)
        ground_truth[png_name] = {
            "source_file": image["file"],
            "width": image["width"],
            "height": image["height"],
            "objects": image["objects"],
        }
        records.append({**image, "png": png_name})
    (args.test_dir / "ground_truth.json").write_text(json.dumps(ground_truth, indent=2))
    print(f"wrote {len(ground_truth)} test PNG files and ground_truth.json to {args.test_dir}")

    # The category IDs of the export are the class IDs the trained model predicts.
    class_map_file = args.test_dir / "class_map.json"
    class_map_file.write_text(json.dumps({str(k): v for k, v in sorted(class_map.items())}, indent=2))
    print(f"class map of the dataset export: {dict(sorted(class_map.items()))} -> {class_map_file}")

    print("images for the app self-test and demo:")
    for index, image in enumerate(pick_for_app(records, args.app_count), start=1):
        target = args.app_dir / f"board-{index:02d}.png"
        target.write_bytes((args.test_dir / image["png"]).read_bytes())
        classes = Counter(o["class_name"] for o in image["objects"])
        print(f"  {target.name} <- {image['png']} ({image['width']}x{image['height']}) {dict(sorted(classes.items()))}")
        ground_truth[image["png"]]["app_file"] = target.name
    (args.test_dir / "ground_truth.json").write_text(json.dumps(ground_truth, indent=2))

    # The test Mac has no camera. A video of three boards on a conveyor tests the video input, which
    # sends its frames down the same path as camera frames.
    boards = sorted(args.app_dir.glob("board-*.png"))
    video = args.app_dir / "inspection-line.mp4"
    plan = write_video([boards[0], boards[len(boards) // 2], boards[-1]], video)
    (args.app_dir / "inspection-line.json").write_text(json.dumps(plan, indent=2))
    print(f"  {video.name}: {plan['size'][0]}x{plan['size'][1]}, {plan['frames']} frames in {plan['seconds']} s "
          f"({plan['fps']} frames/s while a board moves, {plan['still_fps']} while it stands still), "
          f"{video.stat().st_size / 1e6:.1f} MB")
    for board in plan["boards"]:
        print(f"    {board['board']} stands still from {board['still'][0]} s to {board['still'][1]} s")


if __name__ == "__main__":
    main()
