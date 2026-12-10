"""Export RF-DETR Nano to native Core ML packages (.mlpackage).

Follows the RF-DETR CoreML export guide:
https://rfdetr.roboflow.com/latest/exports/coreml/

Two packages are written to --output-dir:
  rfdetr-nano_fp16-ane.mlpackage  FP16, Neural Engine graph. This one goes into the iOS app.
  rfdetr-nano_fp32.mlpackage      FP32 default. Used only as a reference in validate_coreml.py.

Each package gets a <package>.rfdetr.json sidecar with the prediction contract
(input shape, normalization, class names, number of selected queries).
"""

import argparse

from rfdetr import RFDETRNano


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--output-dir", default="output")
    parser.add_argument(
        "--weights",
        default=None,
        help="Fine-tuned RF-DETR Nano checkpoint (.pth). Leave empty to export the COCO-pretrained model.",
    )
    args = parser.parse_args()

    model = RFDETRNano() if args.weights is None else RFDETRNano(pretrain_weights=args.weights)

    # FP16 package with the Neural Engine rewrite, for iPhone.
    ane_package = model.export(
        format="coreml",
        output_dir=args.output_dir,
        coreml_precision="float16",
        coreml_neural_engine=True,
    )
    print(f"iPhone package: {ane_package}")

    # Default FP32 package, the reference for parity checks on a Mac.
    fp32_package = model.export(format="coreml", output_dir=args.output_dir)
    print(f"FP32 reference package: {fp32_package}")


if __name__ == "__main__":
    main()
