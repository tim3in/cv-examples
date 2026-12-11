"""Check the Swift preprocessing and decoding logic against rfdetr.

RFDETRDetector.swift resizes frames and decodes the model outputs by hand, and it can work on a
region of the frame (the square inspection area). This script rebuilds those loops in NumPy,
line for line, and compares them with the helpers rfdetr uses for exported models
(preprocess_to_nchw and decode_detections).

Usage (from the rfdetr-macos-coreml folder):
    python python/check_swift_logic.py --package output/rfdetr-small_fp32.mlpackage \
        --class-map ci-assets/test_images/class_map.json
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image
from rfdetr.export.inference import decode_detections, preprocess_to_nchw

from trained_model import class_names_for

MEAN = np.array([0.485, 0.456, 0.406], np.float32)
STD = np.array([0.229, 0.224, 0.225], np.float32)


def samples(output: int, source: int, offset: int):
    """RFDETRDetector.samples(output:input:offset:) in Swift."""
    scale = np.float32(source) / np.float32(output)
    rows = []
    for index in range(output):
        position = max((np.float32(index) + np.float32(0.5)) * scale - np.float32(0.5), np.float32(0))
        low = min(int(position), source - 1)
        rows.append((offset + low, offset + min(low + 1, source - 1), np.float32(position - low)))
    return rows


def swift_preprocess(rgb: np.ndarray, size: int, region: tuple[int, int, int, int]) -> np.ndarray:
    """RFDETRDetector.preprocess(_:region:) in Swift. region is (x, y, width, height) in pixels."""
    rx, ry, rw, rh = region
    xs, ys = samples(size, rw, rx), samples(size, rh, ry)
    x0, x1, wx = (np.array(v) for v in zip(*xs))
    y0, y1, wy = (np.array(v) for v in zip(*ys))
    image = rgb.astype(np.float32)
    wx, wy = wx.astype(np.float32)[None, :, None], wy.astype(np.float32)[:, None, None]
    upper = (1 - wx) * image[y0][:, x0] + wx * image[y0][:, x1]
    lower = (1 - wx) * image[y1][:, x0] + wx * image[y1][:, x1]
    value = (1 - wy) * upper + wy * lower
    return (value * (1 / (255 * STD)) - MEAN / STD).transpose(2, 0, 1)


def swift_decode(boxes, logits, region, threshold, names, num_select=300):
    """RFDETRDetector.decode(...) in Swift. Boxes come back in frame pixels."""
    rx, ry, rw, rh = region
    queries, classes = logits.shape
    scores = 1 / (1 + np.exp(-logits.astype(np.float32)))
    pairs = [(scores[q, c], q * classes + c) for q in range(queries) for c in range(classes) if scores[q, c] > threshold]
    pairs.sort(key=lambda pair: (-pair[0], pair[1]))
    out = []
    for score, flat in pairs[:num_select]:
        query, class_id = divmod(flat, classes)
        if class_id not in names:
            continue
        cx, cy, w, h = boxes[query]
        box = [rx + min(max((cx - w / 2) * rw, 0), rw), ry + min(max((cy - h / 2) * rh, 0), rh),
               rx + min(max((cx + w / 2) * rw, 0), rw), ry + min(max((cy + h / 2) * rh, 0), rh)]
        out.append((class_id, score, box))
    return out


def square_region(width: int, height: int) -> tuple[int, int, int, int]:
    """InspectionPipeline.squareRegion(width:height:) in Swift: the centered square."""
    side = min(width, height)
    return ((width - side) // 2, (height - side) // 2, side, side)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--package", type=Path, default=None, help="Exported package, for its input size and classes")
    parser.add_argument("--class-map", type=Path, default=None, help="class_map.json of the dataset export")
    args = parser.parse_args()

    size, names, slots = 512, {1, 2, 3}, 5
    if args.package is not None:
        contract = json.loads(Path(f"{args.package}.rfdetr.json").read_text())["metadata"]
        size = int(contract["input_shape"][2])
        names = set(class_names_for(args.package, args.class_map))
        # The labels output has one slot per class ID of the model plus one more.
        slots = int(contract.get("num_classes", max(names))) + 1
    print(f"input size {size}, {slots} class slots, slots with a name {sorted(names)}")

    rng = np.random.default_rng(0)
    for width, height in [(600, 600), (1280, 720), (1920, 1080), (640, 427)]:
        rgb = rng.integers(0, 256, (height, width, 3), dtype=np.uint8)
        for region_name, region in [("full frame", (0, 0, width, height)), ("square area", square_region(width, height))]:
            rx, ry, rw, rh = region
            crop = Image.fromarray(rgb[ry:ry + rh, rx:rx + rw])
            reference = preprocess_to_nchw(crop, size, size)[0]
            diff = np.abs(swift_preprocess(rgb, size, region) - reference).max()
            print(f"preprocess {width} x {height}, {region_name} {region}: max difference {diff:.2e}")

    worst, total = 0.0, 0
    for trial in range(20):
        logits = rng.normal(-4, 3, (300, slots)).astype(np.float32)
        boxes = rng.uniform(0.05, 0.95, (300, 4)).astype(np.float32)
        threshold = float(rng.choice([0.3, 0.5, 0.7]))
        region = (0, 0, 600, 600) if trial % 2 == 0 else square_region(1280, 720)
        rx, ry, rw, rh = region
        reference = decode_detections(boxes, logits, (rw, rh), threshold=threshold)
        keep = [i for i, c in enumerate(reference.class_id) if int(c) in names]
        mine = swift_decode(boxes, logits, region, threshold, names)
        assert len(mine) == len(keep), (len(mine), len(keep))
        for (class_id, score, box), i in zip(mine, keep):
            assert class_id == int(reference.class_id[i])
            expected = reference.xyxy[i] + np.array([rx, ry, rx, ry])
            worst = max(worst, abs(score - float(reference.confidence[i])), float(np.abs(np.array(box) - expected).max()))
        total += len(mine)
    print(f"decode: {total} detections in 20 random trials, all identical, largest difference {worst:.2e}")


if __name__ == "__main__":
    main()
