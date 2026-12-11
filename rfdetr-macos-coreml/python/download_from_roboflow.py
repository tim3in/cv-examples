"""Download the trained RF-DETR weights and the dataset version from Roboflow.

Uses the Roboflow Python SDK, as in the Roboflow docs:
- Weights: https://docs.roboflow.com/models/model-weights/download-roboflow-model-weights (Method B)
- Dataset: https://docs.roboflow.com/developer/python-sdk/download-a-dataset

Set ROBOFLOW_API_KEY in the environment first.

Usage (from the rfdetr-macos-coreml folder):
    python python/download_from_roboflow.py --project pcb-defect-detection-kfj7u --version 3 --output roboflow-assets
"""

import argparse
import os
from pathlib import Path

from roboflow import Roboflow


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--workspace", default=None, help="Workspace ID. Leave empty for the API key's workspace.")
    parser.add_argument("--project", default="pcb-defect-detection-kfj7u")
    parser.add_argument("--version", type=int, default=3)
    parser.add_argument("--output", type=Path, default=Path("roboflow-assets"))
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    rf = Roboflow(api_key=os.environ["ROBOFLOW_API_KEY"])
    version = rf.workspace(args.workspace).project(args.project).version(args.version)

    # Trained weights. The SDK saves them as weights.pt in the given folder.
    model = version.models()[0]
    weights = model.download(location=str(args.output))
    print(f"weights: {weights}")

    # The same dataset version in COCO format, with train, valid and test folders.
    dataset = version.download(model_format="coco", location=str(args.output / "dataset"))
    print(f"dataset: {dataset.location}")


if __name__ == "__main__":
    main()
