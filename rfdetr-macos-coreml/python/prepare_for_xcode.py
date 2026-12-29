"""Prepare an exported RF-DETR Core ML package for Xcode.

The RF-DETR exporter keeps the tensor names that coremltools inferred (for example
"tensors", "concat_2" and "linear_30"), and its docs say to match outputs by position.
This script renames the input to "input" and the outputs, by position, to "dets" and "labels",
the order of the ONNX output_names contract in those docs. It also copies the metadata of the
.rfdetr.json file next to the package
into the model metadata, so the Swift app can read class names and normalization
values straight from the model. The same metadata shows in Xcode's model viewer.

The model graph and weights are not changed.

Usage (from the rfdetr-macos-coreml folder):
    python python/prepare_for_xcode.py output/rfdetr-small_fp32.mlpackage \
        macos/PCBInspector/Models/PCBDefectDetector.mlpackage --class-map ci-assets/test_images/class_map.json
"""

import argparse
import json
from pathlib import Path

import coremltools as ct


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("package", type=Path, help="Package written by model.export(format='coreml')")
    parser.add_argument("output", type=Path, help="Where to write the Xcode-ready package")
    parser.add_argument("--class-map", type=Path, default=None,
                        help="class_map.json of the dataset export, when its IDs differ from the exporter's")
    args = parser.parse_args()

    sidecar = Path(f"{args.package}.rfdetr.json")
    contract = json.loads(sidecar.read_text())["metadata"]
    if args.class_map is not None:
        # A model trained on a Roboflow COCO export predicts the category IDs of that export.
        contract["class_id_to_name"] = json.loads(args.class_map.read_text())

    # skip_model_load: only the spec is edited, so the model is not compiled here.
    model = ct.models.MLModel(str(args.package), skip_model_load=True)
    spec = model.get_spec()

    # Outputs are positional: 0 = boxes (cxcywh, normalized), 1 = class logits.
    input_name = spec.description.input[0].name
    box_name, logit_name = (feature.name for feature in spec.description.output)
    ct.utils.rename_feature(spec, input_name, "input")
    ct.utils.rename_feature(spec, box_name, "dets")
    ct.utils.rename_feature(spec, logit_name, "labels")

    prepared = ct.models.MLModel(spec, weights_dir=model.weights_dir, skip_model_load=True)

    height, width = contract["input_shape"][2], contract["input_shape"][3]
    num_classes = spec.description.output[1].type.multiArrayType.shape[-1]
    prepared.short_description = (
        f"PCB defect detector, fine-tuned {contract['variant']} exported with rfdetr {contract['producer_version']}"
    )
    prepared.author = "Roboflow RF-DETR (Apache 2.0)"
    prepared.license = "Apache-2.0"
    prepared.input_description["input"] = (
        f"RGB image, 1 x 3 x {height} x {width}, bilinear resize without antialiasing, "
        "scaled to [0, 1], then normalized with the ImageNet mean and std"
    )
    prepared.output_description["dets"] = "Boxes per query as (cx, cy, w, h), normalized to [0, 1]"
    prepared.output_description["labels"] = f"Class logits per query, {num_classes} class slots, apply sigmoid"

    metadata = prepared.user_defined_metadata
    metadata.update({key: value for key, value in model.user_defined_metadata.items()})
    metadata["rfdetr.variant"] = str(contract["variant"])
    metadata["rfdetr.class_id_to_name"] = json.dumps(contract["class_id_to_name"])
    metadata["rfdetr.means"] = json.dumps(contract["means"])
    metadata["rfdetr.stds"] = json.dumps(contract["stds"])
    metadata["rfdetr.num_select"] = str(contract["num_select"])
    metadata["rfdetr.box_format"] = str(contract["box_format"])
    metadata["rfdetr.precision"] = "FP16" if "_fp16" in args.package.name else "FP32"

    args.output.parent.mkdir(parents=True, exist_ok=True)
    prepared.save(str(args.output))

    saved = ct.utils.load_spec(str(args.output))
    for feature in saved.description.input:
        print("input ", feature.name, list(feature.type.multiArrayType.shape))
    for feature in saved.description.output:
        print("output", feature.name, list(feature.type.multiArrayType.shape))
    print(f"classes: {contract['class_id_to_name']}, {num_classes} slots")
    print(f"saved: {args.output}")


if __name__ == "__main__":
    main()
