"""Helpers that compare two sets of detections for the same image."""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np


@dataclass
class DetectionSet:
    xyxy: np.ndarray  # (N, 4) pixels
    class_id: np.ndarray  # (N,)
    confidence: np.ndarray  # (N,)

    @classmethod
    def from_supervision(cls, detections) -> "DetectionSet":
        return cls(
            xyxy=np.asarray(detections.xyxy, dtype=np.float64).reshape(-1, 4),
            class_id=np.asarray(detections.class_id, dtype=np.int64).reshape(-1),
            confidence=np.asarray(detections.confidence, dtype=np.float64).reshape(-1),
        )

    @classmethod
    def from_swift(cls, records: list[dict]) -> "DetectionSet":
        return cls(
            xyxy=np.asarray([r["box"] for r in records], dtype=np.float64).reshape(-1, 4),
            class_id=np.asarray([r["classId"] for r in records], dtype=np.int64).reshape(-1),
            confidence=np.asarray([r["score"] for r in records], dtype=np.float64).reshape(-1),
        )

    def __len__(self) -> int:
        return len(self.class_id)


def box_iou(a: np.ndarray, b: np.ndarray) -> float:
    x1, y1 = max(a[0], b[0]), max(a[1], b[1])
    x2, y2 = min(a[2], b[2]), min(a[3], b[3])
    inter = max(0.0, x2 - x1) * max(0.0, y2 - y1)
    union = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return float(inter / union) if union > 0 else 0.0


def compare(reference: DetectionSet, test: DetectionSet, iou_threshold: float = 0.5) -> dict:
    """Greedy one-to-one matching by class and IoU, highest reference score first."""
    used: set[int] = set()
    pairs: list[tuple[int, int, float]] = []
    for i in np.argsort(-reference.confidence):
        best_j, best_iou = None, iou_threshold
        for j in range(len(test)):
            if j in used or test.class_id[j] != reference.class_id[i]:
                continue
            iou = box_iou(reference.xyxy[i], test.xyxy[j])
            if iou >= best_iou:
                best_j, best_iou = j, iou
        if best_j is not None:
            used.add(best_j)
            pairs.append((int(i), best_j, best_iou))

    result = {
        "reference_count": len(reference),
        "test_count": len(test),
        "matched": len(pairs),
        "only_in_reference": len(reference) - len(pairs),
        "only_in_test": len(test) - len(pairs),
        "mean_iou": None,
        "min_iou": None,
        "max_score_diff": None,
        "max_box_diff_px": None,
    }
    if pairs:
        result["mean_iou"] = float(np.mean([p[2] for p in pairs]))
        result["min_iou"] = float(np.min([p[2] for p in pairs]))
        result["max_score_diff"] = float(
            max(abs(reference.confidence[i] - test.confidence[j]) for i, j, _ in pairs))
        result["max_box_diff_px"] = float(
            max(np.abs(reference.xyxy[i] - test.xyxy[j]).max() for i, j, _ in pairs))
    return result


def fmt(value, digits: int = 4) -> str:
    if value is None:
        return "n/a"
    if isinstance(value, float):
        return f"{value:.{digits}f}"
    return str(value)
