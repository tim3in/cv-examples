"""Check the report of validate_coreml.py (Step 2 of the post) and fail when the FP32 package and PyTorch differ.

The FP32 package must match every PyTorch detection above the threshold one to one, with no extra
Core ML detection, and the two mAP@50 values must agree within 0.002. The FP16 package is only reported,
because the app ships the FP32 package.

Also records the PyTorch version and device of the reader's environment.

Usage: python ci/check_validation.py --report <reader>/ci-output/validation/report.json --output <file>
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

MAP_TOLERANCE = 0.002


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    report = json.loads(args.report.read_text())
    lines = [f"machine: {report.get('machine')}"]
    try:
        import torch

        lines.append(f"torch {torch.__version__}, MPS available: {torch.backends.mps.is_available()}")
    except ImportError:
        lines.append("torch is not importable in this environment")

    failures = []
    for name, totals in report["totals"].items():
        lines.append(
            f"{name}: {totals['matched']} of {totals['pytorch_boxes']} PyTorch detections matched, "
            f"{totals['coreml_boxes']} Core ML detections, lowest IoU {totals['lowest_iou']}, "
            f"largest score difference {totals['max_score_diff']}, largest box difference {totals['max_box_diff_px']} px")
    fp32 = report["totals"]["Core ML FP32"]
    if not fp32["matched"] == fp32["pytorch_boxes"] == fp32["coreml_boxes"]:
        failures.append("Core ML FP32 does not match every PyTorch detection one to one")

    accuracy = report["accuracy"]
    for name, values in accuracy.items():
        lines.append(f"{name}: mAP@50 {values['mAP50']:.4f}, mAP@50:95 {values['mAP50_95']:.4f}, "
                     f"{values['defects_found']} of {values['labeled_defects']} defects, "
                     f"{values['false_detections']} false detections")
    difference = abs(accuracy["PyTorch"]["mAP50"] - accuracy["Core ML FP32"]["mAP50"])
    lines.append(f"mAP@50 difference between PyTorch and Core ML FP32: {difference:.4f} (tolerance {MAP_TOLERANCE})")
    if difference > MAP_TOLERANCE:
        failures.append("the mAP@50 of PyTorch and Core ML FP32 differ by more than the tolerance")

    lines.append("result: " + ("passed" if not failures else "FAILED, " + "; ".join(failures)))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
