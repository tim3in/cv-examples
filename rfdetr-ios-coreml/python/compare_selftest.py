"""Compare the Swift app's self-test detections with Python on the same images (macOS only).

The app runs RF-DETR on each bundled selftest-*.png and writes selftest.json. This script runs the
same Core ML package through RFDETRInference, and PyTorch eager, on the same PNG files, then reports
how closely the Swift preprocessing and decoding match.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import supervision as sv
from PIL import Image
from rfdetr import RFDETRInference, RFDETRNano
from rfdetr.assets.coco_classes import COCO_CLASSES

from parity import DetectionSet, compare, fmt


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--swift", type=Path, required=True, help="selftest.json written by the app")
    parser.add_argument("--images", type=Path, required=True, help="Folder with the selftest-*.png files")
    parser.add_argument("--package", type=Path, required=True, help="Exported package the app was built from")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    swift = json.loads(args.swift.read_text())
    threshold = float(swift["threshold"])
    coreml = RFDETRInference(args.package, device="cpu")
    pytorch = RFDETRNano(device="cpu")

    rows = []
    report = {"threshold": threshold, "images": {}}
    for entry in swift["images"]:
        path = args.images / entry["file"]
        image = Image.open(path).convert("RGB")
        swift_set = DetectionSet.from_swift(entry["detections"])
        python_coreml = DetectionSet.from_supervision(coreml.predict(image, threshold=threshold))
        python_torch = DetectionSet.from_supervision(pytorch.predict(image, threshold=threshold))
        vs_coreml = compare(python_coreml, swift_set)
        vs_torch = compare(python_torch, swift_set)
        report["images"][entry["file"]] = {
            "swift_simulator_ms": {k: entry[k] for k in ("preprocessMs", "inferenceMs", "postprocessMs")},
            "swift_vs_python_coreml": vs_coreml,
            "swift_vs_pytorch": vs_torch,
        }
        for label, stats in (("Python Core ML (same package)", vs_coreml), ("PyTorch eager", vs_torch)):
            rows.append(
                f"| {entry['file']} | {label} | {stats['reference_count']} | {stats['test_count']} | "
                f"{stats['matched']} | {fmt(stats['mean_iou'])} | {fmt(stats['max_score_diff'])} | "
                f"{fmt(stats['max_box_diff_px'], 2)} |")

        # Draw the Swift app's own boxes on the image as a visual check.
        detections = sv.Detections(
            xyxy=swift_set.xyxy.astype(np.float32),
            class_id=swift_set.class_id,
            confidence=swift_set.confidence.astype(np.float32),
        )
        labels = [f"{COCO_CLASSES.get(int(c), str(int(c)))} {s:.2f}" for c, s in zip(detections.class_id, detections.confidence)]
        canvas = sv.BoxAnnotator(thickness=3).annotate(image.copy(), detections)
        canvas = sv.LabelAnnotator(text_scale=0.6, text_padding=4).annotate(canvas, detections, labels=labels)
        canvas.save(args.output / f"{path.stem}-swift.jpg", quality=90)

    (args.output / "report.json").write_text(json.dumps(report, indent=2))
    lines = [
        f"Threshold {threshold}. Swift results come from the app running in the iOS Simulator.",
        "",
        "| Image | Reference | Reference boxes | Swift boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
        *rows,
    ]
    (args.output / "report.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
