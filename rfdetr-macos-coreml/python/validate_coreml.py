"""Check that the exported Core ML packages give the same detections and accuracy as PyTorch.

Runs on macOS only, because the Core ML runtime exists only on Apple platforms.
The exported packages are loaded with RFDETRInference, as in the RF-DETR CoreML guide:
https://rfdetr.roboflow.com/1.13.1/exports/coreml/
PyTorch and Core ML both run on the CPU, so the check gives the same result on every Mac.

For every test image:
1. Detections above the confidence threshold are matched one to one between PyTorch and Core ML.
2. Predictions at a low threshold are scored against the ground truth (mAP@50 and mAP@50:95).

Writes report.json, report.md and annotated images (ground truth, PyTorch, Core ML) to --output.
"""

from __future__ import annotations

import argparse
import json
import platform
import time
from pathlib import Path

import numpy as np
import supervision as sv
from PIL import Image, ImageDraw
from rfdetr import RFDETRInference
from supervision.metrics import MeanAveragePrecision

from parity import DetectionSet, compare, fmt
from trained_model import class_names_for, describe, load_trained_model

THRESHOLD = 0.5
LOW_THRESHOLD = 0.01  # scores for mAP use (almost) every prediction
# Same class colors as the Roboflow project and the macOS app.
CLASS_COLORS = {"missing_hole": "#C7FC00", "mouse_bite": "#8622FF", "open_circuit": "#FE0056"}
FALLBACK_COLORS = ["#00B7EB", "#FF8000", "#00D9A3", "#FF4FA3"]


def palette_for(names: dict[int, str]) -> sv.ColorPalette:
    """One color per class id, so the palette index is the class id."""
    size = max(names, default=0) + 1
    return sv.ColorPalette.from_hex(
        [CLASS_COLORS.get(names.get(i, ""), FALLBACK_COLORS[i % len(FALLBACK_COLORS)]) for i in range(size)])


def above(detections: sv.Detections, threshold: float) -> sv.Detections:
    """Same rule as rfdetr post-processing: scores strictly above the threshold."""
    return detections[detections.confidence > threshold]


def targets_for(objects: list[dict], name_to_id: dict[str, int]) -> sv.Detections:
    if not objects:
        return sv.Detections(xyxy=np.empty((0, 4), dtype=np.float32), class_id=np.empty(0, dtype=int))
    return sv.Detections(
        xyxy=np.array([o["box"] for o in objects], dtype=np.float32),
        class_id=np.array([name_to_id[o["class_name"]] for o in objects], dtype=int),
    )


def annotate(image: Image.Image, detections: sv.Detections, names: dict[int, str], title: str) -> Image.Image:
    color_lookup = sv.ColorLookup.CLASS
    colors = palette_for(names)
    labels = [
        names.get(int(c), str(int(c))) + ("" if s is None else f" {s:.2f}")
        for c, s in zip(detections.class_id, detections.confidence if detections.confidence is not None
                        else [None] * len(detections))
    ]
    canvas = image.copy()
    canvas = sv.BoxAnnotator(color=colors, thickness=2, color_lookup=color_lookup).annotate(canvas, detections)
    # White text on the purple class, black text on the bright ones.
    text_colors = sv.ColorPalette.from_hex(
        ["#FFFFFF" if names.get(i) == "mouse_bite" else "#000000" for i in range(len(colors.colors))])
    canvas = sv.LabelAnnotator(color=colors, text_scale=0.45, text_padding=3, text_color=text_colors,
                               color_lookup=color_lookup).annotate(canvas, detections, labels=labels)
    header = Image.new("RGB", (canvas.width, 34), (24, 24, 32))
    ImageDraw.Draw(header).text((10, 10), title, fill=(255, 255, 255))
    out = Image.new("RGB", (canvas.width, canvas.height + header.height))
    out.paste(header, (0, 0))
    out.paste(canvas, (0, header.height))
    return out


def side_by_side(panels: list[Image.Image]) -> Image.Image:
    gap = 12
    width = sum(p.width for p in panels) + gap * (len(panels) - 1)
    out = Image.new("RGB", (width, max(p.height for p in panels)), (255, 255, 255))
    x = 0
    for panel in panels:
        out.paste(panel, (x, 0))
        x += panel.width + gap
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--images", type=Path, required=True, help="Folder with test PNGs and ground_truth.json")
    parser.add_argument("--weights", type=Path, required=True, help="weights.pt downloaded from Roboflow")
    parser.add_argument("--packages", type=Path, default=Path("output"))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--examples", type=int, default=4, help="How many annotated comparison images to save")
    parser.add_argument("--class-map", type=Path, default=None, help="class_map.json of the dataset export")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    # prepare_test_images.py writes the labels of every test image to ground_truth.json.
    ground_truth = json.loads((args.images / "ground_truth.json").read_text())
    fp32 = next(args.packages.glob("*_fp32.mlpackage"))
    fp16 = next(args.packages.glob("*_fp16.mlpackage"))
    names = class_names_for(fp32, args.class_map)
    name_to_id = {name: class_id for class_id, name in names.items()}

    pytorch = load_trained_model(args.weights)
    print("PyTorch model:", json.dumps(describe(pytorch), default=str))
    runtimes = {
        "Core ML FP32": RFDETRInference(fp32, device="cpu"),
        "Core ML FP16": RFDETRInference(fp16, device="cpu"),
    }
    for name, runtime in runtimes.items():
        print(f"loaded {name}: {runtime.runtime_info}")

    all_names = ["PyTorch", *runtimes]
    predictions: dict[str, list[sv.Detections]] = {name: [] for name in all_names}
    timings: dict[str, list[float]] = {name: [] for name in all_names}
    targets: list[sv.Detections] = []
    report = {
        "machine": platform.platform(),
        "processor": platform.processor(),
        "threshold": THRESHOLD,
        "packages": {"fp32": fp32.name, "fp16": fp16.name},
        "images": {},
    }

    files = sorted(p.name for p in args.images.glob("*.png"))
    examples = [f for f in files if "app_file" in ground_truth[f]][: args.examples]
    for file in files:
        image = Image.open(args.images / file).convert("RGB")
        target = targets_for(ground_truth[file]["objects"], name_to_id)
        targets.append(target)
        entry = {"ground_truth_boxes": len(target)}

        results = {}
        for name in all_names:
            runner = pytorch if name == "PyTorch" else runtimes[name]
            if name != "PyTorch":
                runner.predict(image, threshold=LOW_THRESHOLD)  # warm-up, so timing excludes first-call setup
            start = time.perf_counter()
            detections = runner.predict(image, threshold=LOW_THRESHOLD)
            timings[name].append((time.perf_counter() - start) * 1000)
            predictions[name].append(detections)
            results[name] = detections

        reference = DetectionSet.from_supervision(above(results["PyTorch"], THRESHOLD))
        entry["pytorch_boxes"] = len(reference)
        for name in runtimes:
            entry[name] = compare(reference, DetectionSet.from_supervision(above(results[name], THRESHOLD)))
        report["images"][file] = entry

        if file in examples:
            panels = [
                annotate(image, target, names, "Ground truth"),
                annotate(image, above(results["PyTorch"], THRESHOLD), names, "PyTorch (eager)"),
                annotate(image, above(results["Core ML FP32"], THRESHOLD), names, "Core ML FP32"),
            ]
            side_by_side(panels).save(args.output / f"{Path(file).stem}-gt-pytorch-coreml.jpg", quality=90)

    # Accuracy against the ground truth.
    accuracy = {}
    for name in all_names:
        metric = MeanAveragePrecision().update(predictions[name], targets).compute()
        tp = fp = fn = 0
        for prediction, target in zip(predictions[name], targets):
            labeled = DetectionSet(
                xyxy=np.asarray(target.xyxy, dtype=np.float64).reshape(-1, 4),
                class_id=np.asarray(target.class_id, dtype=np.int64).reshape(-1),
                confidence=np.ones(len(target)),
            )
            stats = compare(labeled, DetectionSet.from_supervision(above(prediction, THRESHOLD)))
            tp += stats["matched"]
            fn += stats["only_in_reference"]
            fp += stats["only_in_test"]
        accuracy[name] = {
            "mAP50": float(metric.map50),
            "mAP50_95": float(metric.map50_95),
            "precision": tp / (tp + fp) if tp + fp else None,
            "recall": tp / (tp + fn) if tp + fn else None,
            "defects_found": tp,
            "labeled_defects": tp + fn,
            "false_detections": fp,
            "median_ms": float(np.median(timings[name])),
        }
    report["accuracy"] = accuracy
    report["median_ms"] = {name: float(np.median(timings[name])) for name in all_names}

    totals = {}
    for name in runtimes:
        rows = [report["images"][f][name] for f in files]
        ious = [r["min_iou"] for r in rows if r["min_iou"] is not None]
        totals[name] = {
            "pytorch_boxes": sum(r["reference_count"] for r in rows),
            "coreml_boxes": sum(r["test_count"] for r in rows),
            "matched": sum(r["matched"] for r in rows),
            "lowest_iou": min(ious) if ious else None,
            "max_score_diff": max(0.0 if r["max_score_diff"] is None else r["max_score_diff"] for r in rows),
            "max_box_diff_px": max(0.0 if r["max_box_diff_px"] is None else r["max_box_diff_px"] for r in rows),
        }
    report["totals"] = totals
    (args.output / "report.json").write_text(json.dumps(report, indent=2, default=str))

    lines = [
        f"{len(files)} test images. Detections above {THRESHOLD} are matched one to one (same class, IoU of 0.5 or more).",
        f"Machine: {report['machine']}. PyTorch and Core ML run on the CPU.",
        "",
        "| Runtime | PyTorch boxes | Core ML boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for name, t in totals.items():
        lines.append(f"| {name} | {t['pytorch_boxes']} | {t['coreml_boxes']} | {t['matched']} | "
                     f"{fmt(t['lowest_iou'])} | {fmt(t['max_score_diff'])} | {fmt(t['max_box_diff_px'], 2)} |")
    lines += [
        "",
        f"Accuracy against the ground truth ({sum(len(t) for t in targets)} labeled defects).",
        "",
        f"| Runtime | mAP@50 | mAP@50:95 | Precision at {THRESHOLD} | Recall at {THRESHOLD} | Median ms |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for name, a in accuracy.items():
        lines.append(f"| {name} | {a['mAP50']:.4f} | {a['mAP50_95']:.4f} | {fmt(a['precision'])} | "
                     f"{fmt(a['recall'])} | {a['median_ms']:.1f} |")
    (args.output / "report.md").write_text("\n".join(lines) + "\n")

    # A short summary on the screen. report.json has every image.
    summary = [
        f"Checked {len(files)} test images with {sum(len(t) for t in targets)} labeled defects. "
        "PyTorch and Core ML run on the CPU in this check.",
        "",
        f"Core ML against PyTorch, detections above {THRESHOLD}:",
    ]
    for name, t in totals.items():
        summary.append(
            f"  {name}: {t['matched']} of {t['pytorch_boxes']} PyTorch detections matched, "
            f"lowest IoU {fmt(t['lowest_iou'])}, largest box difference {fmt(t['max_box_diff_px'], 2)} px")
    summary += ["", "Accuracy against the labels:"]
    for name, a in accuracy.items():
        summary.append(
            f"  {name}: mAP@50 {a['mAP50']:.4f}, above {THRESHOLD} it finds {a['defects_found']} of "
            f"{a['labeled_defects']} defects with {a['false_detections']} false detections, "
            f"{a['median_ms']:.1f} ms per image")
    print("\n".join(summary))


if __name__ == "__main__":
    main()
