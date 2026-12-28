"""Export RF-DETR Nano to Core ML and save the package in the Xcode project.

Run from the rfdetr-ios-coreml folder:

    python python/export_coreml.py

Guide: https://rfdetr.roboflow.com/latest/exports/coreml/
"""

from rfdetr import RFDETRNano

from prepare_for_xcode import prepare

model = RFDETRNano()
package = model.export(
    format="coreml",
    output_dir="output",
    coreml_precision="float16",
    coreml_neural_engine=True,
)

prepare(package, "ios/RFDETRLive/Models/RFDETRNano.mlpackage")
