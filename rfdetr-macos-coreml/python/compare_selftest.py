"""Compare the macOS app's self-test detections with Python on the same images (macOS only).

The app runs RF-DETR on each bundled board-*.png and writes selftest.json, plus the input tensor it
built for the first image. This script runs the same Core ML package through RFDETRInference, and
PyTorch eager, on the same PNG files, then reports how closely the Swift preprocessing and decoding
match.

It also checks what the board images cannot show:
- threshold 0, where the app keeps at most num_select pairs, as RF-DETR does;
- the video frames (video.json), where the app analyzes the square inspection area of each frame, or the
  whole frame when that area is turned off. The app saves each analyzed frame, so Python reads the same pixels;
- the fixes from the review of the post (fix-checks.json): the threshold sliders, the board on screen when the
  review threshold moves, the end of an image list, a source change, the CSV export and the self-test log.

The script exits with status 1 when any comparison or fix check fails.

Usage (from the rfdetr-macos-coreml folder):
    python python/compare_selftest.py --swift <app CI folder>/selftest.json --images macos/PCBInspector/SelfTest \
        --package output/rfdetr-small_fp32.mlpackage --weights roboflow-assets/weights.pt \
        --class-map ci-assets/test_images/class_map.json --output ci-output/selftest
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import supervision as sv
from PIL import Image
from rfdetr import RFDETRInference
from rfdetr.export.inference import preprocess_to_nchw

from parity import DetectionSet, compare, fmt
from trained_model import class_names_for, load_trained_model
from validate_coreml import above, annotate

FLOOR = 0.1  # InspectionPipeline.detectionFloor: the lowest score the app's decoder keeps


def rules_verdict(scores: list[float], review: float, fail: float) -> str:
    """InspectionRules on the defects above the review threshold, as the window passes them in."""
    shown = [s for s in scores if s > review]
    highest = max(shown, default=0.0)
    return "FAIL" if highest >= fail else "REVIEW" if highest > review else "PASS"


def judge_fixes(fixes: dict, coreml: RFDETRInference, images: Path) -> list[dict]:
    """One row per fix: what the app did, what it should do, and whether the two agree."""
    rows = []

    def add(check: str, ok: bool, seen: str) -> None:
        rows.append({"check": check, "passed": bool(ok), "seen": seen})

    for key, label in (("reviewOntoFail", "Review slider moved onto the fail threshold"),
                       ("failOntoReview", "Fail slider moved onto the review threshold")):
        review, fail = fixes[key]
        add(f"{label}: the thresholds stay 0.05 apart", round(fail - review, 2) >= 0.05,
            f"review {review:.2f}, fail {fail:.2f}")

    image = Image.open(images / fixes["thresholdBoard"]).convert("RGB")
    python_floor = DetectionSet.from_supervision(above(coreml.predict(image, threshold=0.01), FLOOR))
    stats = compare(python_floor, DetectionSet.from_swift(fixes["decodedAtFloor"]))
    add(f"{fixes['thresholdBoard']}: defects kept at the {FLOOR} floor match Python Core ML at {FLOOR}",
        stats["matched"] == stats["reference_count"] == stats["test_count"],
        f"{stats['matched']} matched, Python {stats['reference_count']}, Swift {stats['test_count']}")
    scores = [d["score"] for d in fixes["decodedAtFloor"]]
    high, low = sum(x > 0.9 for x in scores), sum(x > 0.3 for x in scores)
    add("Review threshold 0.9: the board shows only the defects above 0.9", fixes["shownAtHighReview"] == high,
        f"{fixes['shownAtHighReview']} shown, {high} expected")
    add("Review threshold lowered to 0.3: the defects above 0.3 show at once",
        fixes["shownAfterLowering"] == low and low > high, f"{fixes['shownAfterLowering']} shown, {low} expected")
    add("Lowering the review threshold does not run the model again", not fixes["newModelRunWhileLowering"],
        f"new model run: {fixes['newModelRunWhileLowering']}")
    expected = [rules_verdict(scores, 0.9, 0.95), rules_verdict(scores, 0.3, 0.95), rules_verdict(scores, 0.3, 0.5)]
    seen = [fixes["verdictAtHighReview"], fixes["verdictAfterLowering"], fixes["verdictWithDefaultFail"]]
    add("Verdicts at review 0.9 / fail 0.95, review 0.3 / fail 0.95 and review 0.3 / fail 0.5", seen == expected,
        f"{', '.join(seen)} (expected {', '.join(expected)})")

    add("Next Board on the last picked file keeps the last file", fixes["lastImageIndexBefore"] == 1
        and fixes["lastImageIndexAfter"] == 1, f"index {fixes['lastImageIndexBefore']} -> {fixes['lastImageIndexAfter']}")
    add("Next Board and Advance automatically log no board after the last file",
        fixes["inspectedBefore"] == fixes["inspectedAfter"],
        f"boards logged {fixes['inspectedBefore']} -> {fixes['inspectedAfter']}")
    add("Next Board is turned off on the last file", not fixes["nextBoardEnabledAtEnd"],
        f"enabled: {fixes['nextBoardEnabledAtEnd']}")

    add("A video frame was on screen before the source change", fixes["streamFrameBeforeChange"],
        f"{fixes['streamFrameBeforeChange']}")
    add("A source change clears the board on screen", fixes["clearedAfterChange"], f"{fixes['clearedAfterChange']}")
    add("Inspect Board right after a source change logs nothing", not fixes["inspectBoardLoggedAfterChange"],
        f"logged: {fixes['inspectBoardLoggedAfterChange']}")
    add("After the source change the new image is on screen and no video frame shows up",
        fixes["boardAfterChange"].endswith(".png") and not fixes["streamResultAfterChange"],
        f"{fixes['boardAfterChange']}, video frame seen: {fixes['streamResultAfterChange']}")

    add("Export CSV onto the log file itself keeps the log",
        not fixes["exportOntoItselfError"] and fixes["logLinesBeforeExport"] == fixes["logLinesAfterExport"] > 1,
        f"lines {fixes['logLinesBeforeExport']} -> {fixes['logLinesAfterExport']}"
        + (f", error {fixes['exportOntoItselfError']}" if fixes["exportOntoItselfError"] else ""))
    add("Export CSV to a new file writes an exact copy", fixes["exportCopyMatches"], f"{fixes['exportCopyMatches']}")
    add("The self-test writes its own log, and the normal log gets none of its rows",
        fixes["logFolder"] == "PCBInspector-selftest" and fixes["normalLogRows"] == 0,
        f"folder {fixes['logFolder']}, rows in the normal log {fixes['normalLogRows']}")
    rate = fixes["passed"] / fixes["inspected"] if fixes["inspected"] > 0 else None
    add("Pass rate is passed / inspected", rate is not None and abs(fixes["passRate"] - rate) < 1e-9,
        f"{fixes['passRate']:.4f} = {fixes['passed']} / {fixes['inspected']}")
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--swift", type=Path, required=True, help="selftest.json written by the app")
    parser.add_argument("--images", type=Path, required=True, help="Folder with the board-*.png files")
    parser.add_argument("--package", type=Path, required=True, help="Exported package the app was built from")
    parser.add_argument("--weights", type=Path, required=True, help="weights.pt downloaded from Roboflow")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--class-map", type=Path, default=None, help="class_map.json of the dataset export")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    swift = json.loads(args.swift.read_text())
    names = class_names_for(args.package, args.class_map)
    coreml = RFDETRInference(args.package, device="cpu")
    pytorch = load_trained_model(args.weights)
    report = {"swift_threshold": swift["threshold"], "computeUnits": swift["computeUnits"], "images": {}}

    # 1. The input tensor the app built for its first image against rfdetr's own preprocessing.
    tensor_info = swift.get("inputTensor")
    if tensor_info:
        shape = tensor_info["shape"]
        swift_tensor = np.fromfile(args.swift.parent / tensor_info["file"], dtype="<f4").reshape(shape)
        image = Image.open(args.images / tensor_info["image"]).convert("RGB")
        reference = preprocess_to_nchw(image, shape[2], shape[3])
        diff = float(np.abs(swift_tensor - reference).max())
        report["input_tensor_max_diff"] = diff
        print(f"input tensor for {tensor_info['image']}: shape {shape}, max difference to rfdetr {diff:.2e}")

    # 2. Detections at the app's FAIL threshold and at its REVIEW threshold.
    rows = []
    totals = {}
    for threshold in (0.5, swift["threshold"]):
        for entry in swift["images"]:
            path = args.images / entry["file"]
            image = Image.open(path).convert("RGB")
            records = [d for d in entry["detections"] if d["score"] > threshold]
            swift_set = DetectionSet.from_swift(records)
            python_coreml = DetectionSet.from_supervision(above(coreml.predict(image, threshold=0.01), threshold))
            python_torch = DetectionSet.from_supervision(above(pytorch.predict(image, threshold=0.01), threshold))
            for label, reference in (("Python Core ML (same package)", python_coreml), ("PyTorch eager", python_torch)):
                stats = compare(reference, swift_set)
                key = (threshold, label)
                total = totals.setdefault(key, {"reference": 0, "swift": 0, "matched": 0, "ious": [], "box": 0.0, "score": 0.0})
                total["reference"] += stats["reference_count"]
                total["swift"] += stats["test_count"]
                total["matched"] += stats["matched"]
                if stats["min_iou"] is not None:
                    total["ious"].append(stats["min_iou"])
                total["box"] = max(total["box"], stats["max_box_diff_px"] or 0)
                total["score"] = max(total["score"], stats["max_score_diff"] or 0)
                report["images"].setdefault(entry["file"], {})[f"{label} @ {threshold}"] = stats
                rows.append(
                    f"| {entry['file']} | {threshold} | {label} | {stats['reference_count']} | {stats['test_count']} | "
                    f"{stats['matched']} | {fmt(stats['min_iou'])} | {fmt(stats['max_score_diff'])} | "
                    f"{fmt(stats['max_box_diff_px'], 2)} |")

            if threshold == 0.5:
                detections = sv.Detections(
                    xyxy=swift_set.xyxy.astype(np.float32).reshape(-1, 4),
                    class_id=swift_set.class_id,
                    confidence=swift_set.confidence.astype(np.float32),
                )
                annotate(image, detections, names, "Swift app on macOS").save(
                    args.output / f"{path.stem}-swift.jpg", quality=90)

    # 3. Threshold 0: every pair scores above it, so only the num_select cap limits the app's list.
    zero = swift.get("thresholdZero")
    zero_lines = []
    if zero:
        image = Image.open(args.images / zero["image"]).convert("RGB")
        python_zero = coreml.predict(image, threshold=0.0)
        named = np.isin(python_zero.class_id, list(names))
        python_scores = np.sort(python_zero.confidence[named].astype(np.float64))[::-1]
        swift_scores = np.sort(np.asarray(zero["scores"], dtype=np.float64))[::-1]
        count = min(len(python_scores), len(swift_scores))
        score_diff = float(np.abs(python_scores[:count] - swift_scores[:count]).max()) if count else None
        report["threshold_zero"] = {
            "image": zero["image"], "num_select": zero["numSelect"], "swift_kept": len(swift_scores),
            "python_kept": int(named.sum()), "python_before_names": len(python_zero), "max_score_diff": score_diff}
        zero_lines = [
            "",
            f"Threshold 0 on {zero['image']}: num_select {zero['numSelect']}. Python kept {len(python_zero)} pairs, "
            f"{int(named.sum())} of them with a class name. Swift kept {len(swift_scores)} pairs with a class name. "
            f"Max score difference {fmt(score_diff)}.",
        ]

    # 4. Video frames: the app analyzed the square inspection area of each frame, or the whole frame.
    video_file = args.swift.parent / "video.json"
    video_lines = []
    if video_file.exists():
        video = json.loads(video_file.read_text())
        video_lines = [
            "",
            f"Video {video['source']} ({video['fps']} frames/s):",
            "",
            "| Video frame | Board | Time | Inspection area | Python boxes | Swift boxes | Matched | Lowest IoU | "
            "Max score diff | Max box diff (px) |",
            "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
        ]
        for frame in video["frames"]:
            image = Image.open(args.swift.parent / frame["file"]).convert("RGB")
            x, y, w, h = frame["region"]
            reference = above(coreml.predict(image.crop((x, y, x + w, y + h)), threshold=0.01), frame["threshold"])
            reference.xyxy = reference.xyxy + np.array([x, y, x, y], dtype=np.float32)
            swift_set = DetectionSet.from_swift(frame["detections"])
            stats = compare(DetectionSet.from_supervision(reference), swift_set)
            report.setdefault("video", {})[frame["file"]] = {
                **stats, "board": frame["board"], "time": frame["time"], "still": frame["still"],
                "region": frame["region"], "board_id": frame["boardID"], "verdict": frame["verdict"]}
            video_lines.append(
                f"| {frame['file']} | {frame['board']} | {frame['time']} | {x}, {y}, {w} x {h} | "
                f"{stats['reference_count']} | {stats['test_count']} | {stats['matched']} | {fmt(stats['min_iou'])} | "
                f"{fmt(stats['max_score_diff'])} | {fmt(stats['max_box_diff_px'], 2)} |")
            detections = sv.Detections(
                xyxy=swift_set.xyxy.astype(np.float32).reshape(-1, 4),
                class_id=swift_set.class_id,
                confidence=swift_set.confidence.astype(np.float32),
            )
            annotate(image, detections, names, f"Swift app, {video['source']} at {frame['time']}, {frame['boardID']}").save(
                args.output / f"{Path(frame['file']).stem}-swift.jpg", quality=90)

    summary = []
    for (threshold, label), t in totals.items():
        summary.append(
            f"| {threshold} | {label} | {t['reference']} | {t['swift']} | {t['matched']} | "
            f"{fmt(min(t['ious']) if t['ious'] else None)} | {fmt(t['score'])} | {fmt(t['box'], 2)} |")
        report.setdefault("totals", {})[f"{label} @ {threshold}"] = {
            "reference": t["reference"], "swift": t["swift"], "matched": t["matched"],
            "lowest_iou": min(t["ious"]) if t["ious"] else None, "max_score_diff": t["score"],
            "max_box_diff_px": t["box"],
        }
    # 5. The fixes from the review of the post.
    fixes_file = args.swift.parent / "fix-checks.json"
    fix_lines = []
    if fixes_file.exists():
        fix_rows = judge_fixes(json.loads(fixes_file.read_text()), coreml, args.images)
        report["fix_checks"] = fix_rows
        fix_lines = ["", "Fixes from the review:", "", "| Check | Result | Seen |", "| --- | --- | --- |"]
        fix_lines += [f"| {r['check']} | {'pass' if r['passed'] else 'FAIL'} | {r['seen']} |" for r in fix_rows]

    # Every comparison must agree, or the script fails.
    failures = []
    if report.get("input_tensor_max_diff", 0) > 1e-5:
        failures.append(f"input tensor differs by {report['input_tensor_max_diff']:.2e}")
    for key, t in report.get("totals", {}).items():
        if not t["reference"] == t["swift"] == t["matched"]:
            failures.append(f"{key}: {t['matched']} matched of {t['reference']} reference and {t['swift']} Swift boxes")
    zero_report = report.get("threshold_zero")
    if zero_report and (zero_report["swift_kept"] != zero_report["python_kept"]
                        or (zero_report["max_score_diff"] or 0) > 1e-4):
        failures.append("threshold 0 differs from Python")
    for name, frame in report.get("video", {}).items():
        if not frame["reference_count"] == frame["test_count"] == frame["matched"]:
            failures.append(f"{name}: {frame['matched']} matched of {frame['reference_count']} Python boxes")
    if not fixes_file.exists():
        failures.append("fix-checks.json is missing")
    failures += [f"fix check failed: {r['check']} ({r['seen']})" for r in report.get("fix_checks", []) if not r["passed"]]
    report["failures"] = failures

    (args.output / "report.json").write_text(json.dumps(report, indent=2))
    lines = [
        f"Swift results come from the macOS app ({swift['computeUnits']}).",
        "",
        "| Threshold | Reference | Reference boxes | Swift boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |",
        "| --- | --- | --- | --- | --- | --- | --- | --- |",
        *summary,
        "",
        *zero_lines,
        *video_lines,
        *fix_lines,
        "",
        "Failures: " + ("none" if not failures else "; ".join(failures)),
        "",
        "| Image | Threshold | Reference | Reference boxes | Swift boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |",
        "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
        *rows,
    ]
    (args.output / "report.md").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
