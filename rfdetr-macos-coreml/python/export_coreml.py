"""Export the fine-tuned RF-DETR model to native Core ML packages (.mlpackage).

Follows the RF-DETR Core ML export guide:
https://rfdetr.roboflow.com/1.13.1/exports/coreml/

Two packages are written to --output-dir:
  rfdetr-small_fp32.mlpackage  FP32, the default precision. This one goes into the macOS app.
  rfdetr-small_fp16.mlpackage  FP16, half the size. Checked against PyTorch as a comparison.

Each package gets a <package>.rfdetr.json file next to it with the model's metadata
(input shape, normalization, class names, number of selected queries).

Usage (from the rfdetr-macos-coreml folder):
    python python/export_coreml.py --weights roboflow-assets/weights.pt --output-dir output
"""

import argparse
import json
from pathlib import Path

from rfdetr import RFDETR

from trained_model import describe


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--weights", type=Path, required=True, help="weights.pt downloaded from Roboflow")
    parser.add_argument("--output-dir", type=Path, default=Path("output"))
    args = parser.parse_args()

    # The checkpoint records the model class, the trained resolution and the class names.
    # device="cpu" runs the export on the CPU, also on a Mac where PyTorch could use the GPU.
    model = RFDETR.from_checkpoint(str(args.weights), device="cpu")
    print("loaded model:", json.dumps(describe(model), default=str))

    # FP32 is the default precision of the Core ML export.
    model.export(format="coreml", output_dir=str(args.output_dir))

    # FP16 halves the size of the package. It is kept for the comparison in Step 2.
    model.export(format="coreml", output_dir=str(args.output_dir), coreml_precision="float16")

    for sidecar in sorted(args.output_dir.glob("*.rfdetr.json")):
        print(f"{sidecar.name}: {json.dumps(json.loads(sidecar.read_text())['metadata'])}")


if __name__ == "__main__":
    main()
