"""Check the Swift preprocessing and decoding logic against rfdetr, without a Mac.

RFDETRDetector.swift resizes frames and decodes the model outputs by hand. This script rebuilds
those two loops in NumPy, line for line, and compares them with the helpers rfdetr uses for
exported models (preprocess_to_nchw and decode_detections).
"""

import numpy as np
from PIL import Image
from rfdetr.export.inference import decode_detections, preprocess_to_nchw

MEAN = np.array([0.485, 0.456, 0.406], np.float32)
STD = np.array([0.229, 0.224, 0.225], np.float32)


def samples(output: int, source: int):
    """RFDETRDetector.samples(output:input:) in Swift."""
    scale = np.float32(source) / np.float32(output)
    rows = []
    for index in range(output):
        position = max((np.float32(index) + np.float32(0.5)) * scale - np.float32(0.5), np.float32(0))
        low = min(int(position), source - 1)
        rows.append((low, min(low + 1, source - 1), np.float32(position - low)))
    return rows


def swift_preprocess(rgb: np.ndarray, size: int = 384) -> np.ndarray:
    """RFDETRDetector.preprocess(_:) in Swift, written with NumPy arrays."""
    xs, ys = samples(size, rgb.shape[1]), samples(size, rgb.shape[0])
    x0, x1, wx = (np.array(v) for v in zip(*xs))
    y0, y1, wy = (np.array(v) for v in zip(*ys))
    image = rgb.astype(np.float32)
    wx, wy = wx.astype(np.float32)[None, :, None], wy.astype(np.float32)[:, None, None]
    upper = (1 - wx) * image[y0][:, x0] + wx * image[y0][:, x1]
    lower = (1 - wx) * image[y1][:, x0] + wx * image[y1][:, x1]
    value = (1 - wy) * upper + wy * lower
    return (value * (1 / (255 * STD)) - MEAN / STD).transpose(2, 0, 1)


def swift_decode(boxes, logits, width, height, threshold, names, num_select=300):
    """RFDETRDetector.decode(...) in Swift."""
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
        box = [min(max((cx - w / 2) * width, 0), width), min(max((cy - h / 2) * height, 0), height),
               min(max((cx + w / 2) * width, 0), width), min(max((cy + h / 2) * height, 0), height)]
        out.append((class_id, score, box))
    return out


def main() -> None:
    rng = np.random.default_rng(0)
    for width, height in [(720, 1280), (1280, 720), (640, 427)]:
        rgb = rng.integers(0, 256, (height, width, 3), dtype=np.uint8)
        reference = preprocess_to_nchw(Image.fromarray(rgb), 384, 384)[0]
        diff = np.abs(swift_preprocess(rgb) - reference).max()
        print(f"preprocess {width} x {height}: max difference {diff:.2e}")

    # COCO slots 1..90 without the ten ids that have no class name.
    names = {i for i in range(1, 91)} - {12, 26, 29, 30, 45, 66, 68, 69, 71, 83}
    worst, total = 0.0, 0
    for _ in range(20):
        logits = rng.normal(-4, 3, (300, 91)).astype(np.float32)
        boxes = rng.uniform(0.05, 0.95, (300, 4)).astype(np.float32)
        threshold = float(rng.choice([0.3, 0.5, 0.7]))
        reference = decode_detections(boxes, logits, (720, 1280), threshold=threshold)
        keep = [i for i, c in enumerate(reference.class_id) if int(c) in names]
        mine = swift_decode(boxes, logits, 720, 1280, threshold, names)
        assert len(mine) == len(keep)
        for (class_id, score, box), i in zip(mine, keep):
            assert class_id == int(reference.class_id[i])
            worst = max(worst, abs(score - float(reference.confidence[i])),
                        float(np.abs(np.array(box) - reference.xyxy[i]).max()))
        total += len(mine)
    print(f"decode: {total} detections in 20 random trials, all identical, largest difference {worst:.2e}")


if __name__ == "__main__":
    main()
