"""Export the fine-tuned RF-DETR model to native Core ML packages (.mlpackage).

Follows the RF-DETR Core ML export guide:
https://rfdetr.roboflow.com/latest/exports/coreml/

Two packages are written to --output-dir:
  rfdetr-small_fp32.mlpackage  FP32, the default precision. This one goes into the macOS app.
  rfdetr-small_fp16.mlpackage  FP16, half the size. Checked against PyTorch as a comparison.

Each package gets a <package>.rfdetr.json sidecar with the prediction contract
(input shape, normalization, class names, number of selected queries).

Usage:
    python export_coreml.py --weights weights.pt --output-dir output
"""

import argparse
import json
from pathlib import Path

from trained_model import describe, load_trained_model


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--weights", type=Path, default=None,
                        help="weights.pt downloaded from Roboflow. Leave empty for the COCO-pretrained RF-DETR Small.")
    parser.add_argument("--output-dir", type=Path, default=Path("output"))
    args = parser.parse_args()

    model = load_trained_model(args.weights)
    print("loaded model:", json.dumps(describe(model), default=str))

    # FP32 is the default precision of the Core ML export.
    fp32_package = model.export(format="coreml", output_dir=str(args.output_dir))
    print(f"FP32 package: {fp32_package}")

    # FP16 halves the size of the package.
    fp16_package = model.export(format="coreml", output_dir=str(args.output_dir), coreml_precision="float16")
    print(f"FP16 package: {fp16_package}")

    for sidecar in sorted(args.output_dir.glob("*.rfdetr.json")):
        print(f"{sidecar.name}: {json.dumps(json.loads(sidecar.read_text())['metadata'])}")


if __name__ == "__main__":
    main()
