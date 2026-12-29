"""Load the fine-tuned RF-DETR checkpoint and read its class names."""

from __future__ import annotations

import json
from pathlib import Path

from rfdetr import RFDETR


def load_trained_model(weights: Path):
    """Load the checkpoint downloaded from Roboflow, on the CPU.

    RFDETR.from_checkpoint picks the model class and restores the trained resolution and class names
    recorded in the checkpoint. See "Load and Run Fine-Tuned Model" in https://rfdetr.roboflow.com/1.13.1/learn/train/
    The checkpoint does not store a device, so device="cpu" runs PyTorch on the CPU on every Mac, also where
    it could use the GPU (MPS). See RFDETR.from_checkpoint in https://rfdetr.roboflow.com/1.13.1/reference/rfdetr/
    """
    return RFDETR.from_checkpoint(str(weights), device="cpu")


def describe(model) -> dict:
    """The settings that matter for export and inference."""
    config = model.model_config
    return {
        "class": type(model).__name__,
        "device": str(getattr(config, "device", None)),
        "resolution": getattr(config, "resolution", None),
        "num_classes": getattr(config, "num_classes", None),
        "num_queries": getattr(config, "num_queries", None),
        "num_select": getattr(config, "num_select", None),
        "class_names": getattr(model, "class_names", None),
    }


def class_names_from_sidecar(package: Path) -> dict[int, str]:
    """Class id to name map written by the RF-DETR exporter next to the .mlpackage."""
    sidecar = Path(f"{package}.rfdetr.json")
    contract = json.loads(sidecar.read_text())["metadata"]
    return {int(key): name for key, name in contract["class_id_to_name"].items()}


def class_names_for(package: Path, class_map: Path | None) -> dict[int, str]:
    """The dataset's class map when one is given, otherwise the exporter's.

    A model trained on a Roboflow COCO export predicts the category IDs of that export. The export
    keeps ID 0 for the dataset's group name, so its defect classes start at 1. Print both maps,
    so a difference shows in the log.
    """
    exported = class_names_from_sidecar(package)
    if class_map is None:
        return exported
    dataset = {int(key): name for key, name in json.loads(Path(class_map).read_text()).items()}
    note = "same" if dataset == exported else "different, using the dataset's"
    print(f"class map from the export: {exported}")
    print(f"class map from the dataset: {dataset} ({note})")
    return dataset
