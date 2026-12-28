"""Prepare an exported RF-DETR Core ML package for the Swift app.

The exporter keeps the tensor names that coremltools inferred, and its guide says to match the
outputs by position. This script names the features input, dets and labels, and copies the class
names and the preprocessing values from the .rfdetr.json file into the model metadata, so the app
reads them from the model. The model graph and the weights stay the same.

export_coreml.py calls prepare(). To run it on another package:

    python python/prepare_for_xcode.py output/rfdetr-nano_fp16-ane.mlpackage ios/RFDETRLive/Models/RFDETRNano.mlpackage
"""

import json
import sys
from pathlib import Path

import coremltools as ct


def prepare(package: str | Path, output: str | Path) -> None:
    contract = json.loads(Path(f"{package}.rfdetr.json").read_text())["metadata"]

    # Only the model description changes, so the model is not compiled here.
    model = ct.models.MLModel(str(package), skip_model_load=True)
    spec = model.get_spec()
    features = [feature.name for feature in (*spec.description.input, *spec.description.output)]
    for old_name, new_name in zip(features, ("input", "dets", "labels"), strict=True):
        ct.utils.rename_feature(spec, old_name, new_name)

    prepared = ct.models.MLModel(spec, weights_dir=model.weights_dir, skip_model_load=True)
    prepared.short_description = f"{contract['variant']} object detector, exported with rfdetr {contract['producer_version']}"
    prepared.license = "Apache-2.0"
    for key in ("class_id_to_name", "means", "stds", "num_select"):
        prepared.user_defined_metadata[f"rfdetr.{key}"] = json.dumps(contract[key])

    Path(output).parent.mkdir(parents=True, exist_ok=True)
    prepared.save(str(output))
    print(f"Saved {output}")


if __name__ == "__main__":
    prepare(sys.argv[1], sys.argv[2])
