"""Check that the exported Core ML packages give the same detections as PyTorch.

Runs on macOS only, because the Core ML runtime exists only on Apple platforms.
The packages are loaded with RFDETRInference, as in the RF-DETR Core ML guide:
https://rfdetr.roboflow.com/latest/exports/coreml/
The FP32 package is exported here, because only this check uses it.

Writes report.json, report.md and side-by-side images (PyTorch left, Core ML right) to --output.
"""

from __future__ import annotations

import argparse
import json
import platform
import time
from pathlib import Path

import supervision as sv
from PIL import Image
from rfdetr import RFDETRInference, RFDETRNano
from rfdetr.assets.coco_classes import COCO_CLASSES

from parity import DetectionSet, compare, fmt

THRESHOLD = 0.5


def annotate(image: Image.Image, detections: sv.Detections, title: str) -> Image.Image:
    labels = [
        f"{COCO_CLASSES.get(int(c), str(int(c)))} {s:.2f}"
        for c, s in zip(detections.class_id, detections.confidence)
    ]
    canvas = image.copy()
    canvas = sv.BoxAnnotator(thickness=3).annotate(canvas, detections)
    canvas = sv.LabelAnnotator(text_scale=0.6, text_padding=4).annotate(canvas, detections, labels=labels)
    header = Image.new("RGB", (canvas.width, 44), (24, 24, 32))
    from PIL import ImageDraw

    ImageDraw.Draw(header).text((12, 12), title, fill=(255, 255, 255))
    out = Image.new("RGB", (canvas.width, canvas.height + header.height))
    out.paste(header, (0, 0))
    out.paste(canvas, (0, header.height))
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--images", type=Path, required=True)
    parser.add_argument("--packages", type=Path, default=Path("output"))
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    images = sorted(p for p in args.images.iterdir() if p.suffix.lower() in {".png", ".jpg", ".jpeg"})
    RFDETRNano().export(format="coreml", output_dir=str(args.packages))
    reference_model = RFDETRNano(device="cpu")

    runtimes: dict[str, RFDETRInference] = {}
    for name, package, device in [
        ("Core ML FP32, CPU", "rfdetr-nano_fp32.mlpackage", "cpu"),
        ("Core ML FP16 Neural Engine graph, CPU", "rfdetr-nano_fp16-ane.mlpackage", "cpu"),
        ("Core ML FP16 Neural Engine graph, auto", "rfdetr-nano_fp16-ane.mlpackage", "auto"),
    ]:
        try:
            runtimes[name] = RFDETRInference(args.packages / package, device=device)
            print(f"loaded {name}: {runtimes[name].runtime_info}")
        except Exception as error:  # noqa: BLE001 - report and continue with the other runtimes
            print(f"could not load {name}: {error}")

    report = {
        "machine": platform.platform(),
        "processor": platform.processor(),
        "threshold": THRESHOLD,
        "images": {},
    }
    for path in images:
        image = Image.open(path).convert("RGB")
        start = time.perf_counter()
        reference = reference_model.predict(image, threshold=THRESHOLD)
        torch_ms = (time.perf_counter() - start) * 1000
        entry = {"size": [image.width, image.height], "pytorch": {"count": len(reference), "ms": torch_ms}}

        for name, runtime in runtimes.items():
            try:
                runtime.predict(image, threshold=THRESHOLD)  # warm-up
                start = time.perf_counter()
                detections = runtime.predict(image, threshold=THRESHOLD)
                elapsed = (time.perf_counter() - start) * 1000
            except Exception as error:  # noqa: BLE001 - keep checking the other runtimes
                print(f"{name} failed on {path.name}: {error}")
                entry[name] = {"error": str(error)}
                continue
            stats = compare(DetectionSet.from_supervision(reference), DetectionSet.from_supervision(detections))
            stats["ms"] = elapsed
            entry[name] = stats
            if name == "Core ML FP16 Neural Engine graph, CPU":
                left = annotate(image, reference, "PyTorch (eager)")
                right = annotate(image, detections, "Core ML FP16 Neural Engine graph")
                pair = Image.new("RGB", (left.width + right.width + 16, max(left.height, right.height)), (255, 255, 255))
                pair.paste(left, (0, 0))
                pair.paste(right, (left.width + 16, 0))
                pair.save(args.output / f"{path.stem}-pytorch-vs-coreml.jpg", quality=90)
                annotate(image, detections, "RF-DETR Nano, Core ML").save(
                    args.output / f"{path.stem}-coreml.jpg", quality=90)
        report["images"][path.name] = entry
        print(path.name, json.dumps(entry, default=str))

    (args.output / "report.json").write_text(json.dumps(report, indent=2, default=str))

    lines = [
        f"Threshold {THRESHOLD}. Reference is PyTorch eager on {report['machine']}.",
        "",
        "| Image | Runtime | PyTorch boxes | Core ML boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
    ]
    for image_name, entry in report["images"].items():
        for name in runtimes:
            s = entry[name]
            if "error" in s:
                lines.append(f"| {image_name} | {name} | failed: {s['error'][:80]} | | | | | |")
                continue
            lines.append(
                f"| {image_name} | {name} | {s['reference_count']} | {s['test_count']} | {s['matched']} | "
                f"{fmt(s['mean_iou'])} | {fmt(s['max_score_diff'])} | {fmt(s['max_box_diff_px'], 2)} |")
    (args.output / "report.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
