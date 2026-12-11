# PCB Inspector: RF-DETR in a native macOS app with Core ML

A SwiftUI app for macOS that finds defects on bare printed circuit boards with a fine-tuned
[RF-DETR](https://rfdetr.roboflow.com/latest/) Small model running in [Core ML](https://developer.apple.com/documentation/coreml).
It reads a USB camera or a folder of board images, draws every defect, gives each board a PASS, REVIEW or FAIL
result, and logs every board to a CSV file with an evidence image for each board that does not pass.

The model is the RF-DETR Small model trained on Roboflow for the
[PCB Defect Detection](https://universe.roboflow.com/tim-4ijf0/pcb-defect-detection-kfj7u) dataset
(version 3, classes `missing_hole`, `mouse_bite` and `open_circuit`, CC BY 4.0).

## Folders

| Path | What it holds |
| --- | --- |
| `python/download_from_roboflow.py` | Downloads `weights.pt` and the dataset version with the Roboflow Python SDK |
| `python/export_coreml.py` | Exports FP32 and FP16 `.mlpackage` files with `model.export(format="coreml")` |
| `python/validate_coreml.py` | Compares Core ML with PyTorch on the test split, and both with the ground truth |
| `python/prepare_for_xcode.py` | Names the features `input`, `dets` and `labels` and adds class names to the metadata |
| `python/check_swift_logic.py` | Checks the Swift resize and decode loops against rfdetr's helpers |
| `python/compare_selftest.py` | Compares the app's own detections and input tensor with Python |
| `macos/` | The SwiftUI app and its XcodeGen spec |
| `ci/` | Scripts used by `.github/workflows/rfdetr-macos-coreml.yml` |

## Run it on your Mac

Requirements: a Mac with Apple silicon, macOS 14 or later, Xcode 26, Python 3.12 and a Roboflow API key.

```bash
cd rfdetr-macos-coreml
python -m venv .venv && source .venv/bin/activate
pip install -r python/requirements.txt

# 1. Weights and dataset from Roboflow
export ROBOFLOW_API_KEY=...
python python/download_from_roboflow.py --project pcb-defect-detection-kfj7u --version 3 --output roboflow-assets

# 2. Core ML export and checks
cd python
python export_coreml.py --weights ../roboflow-assets/weights.pt --output-dir ../output
python prepare_test_images.py --dataset ../roboflow-assets/dataset --test-dir ../ci-assets/test_images \
    --app-dir ../macos/PCBInspector/SelfTest --app-count 8
python check_swift_logic.py --package ../output/rfdetr-small_fp32.mlpackage \
    --class-map ../ci-assets/test_images/class_map.json
python validate_coreml.py --images ../ci-assets/test_images --weights ../roboflow-assets/weights.pt \
    --class-map ../ci-assets/test_images/class_map.json --packages ../output --output ../ci-output/validation
python prepare_for_xcode.py ../output/rfdetr-small_fp32.mlpackage ../macos/PCBInspector/Models/PCBDefectDetector.mlpackage \
    --class-map ../ci-assets/test_images/class_map.json

# 3. The app
cd ../macos
brew install xcodegen
xcodegen generate
open PCBInspector.xcodeproj
```

In Xcode, press Run. Pick a camera or open a folder of board images from the toolbar.
Use your own project ID and version to run the app on your own defect classes.

### Class IDs

A model trained on a Roboflow COCO export predicts the category IDs of that export. The export keeps
ID 0 for the dataset's group name, so the defect classes are 1 `missing_hole`, 2 `mouse_bite` and
3 `open_circuit`. The exporter's sidecar numbers the class names from 0. `prepare_test_images.py` writes the
dataset's map to `class_map.json`, and the checks and `prepare_for_xcode.py` use it with `--class-map`.
Without it, every label in the app is shifted by one class.

## How CI runs it

The workflow runs on a GitHub-hosted Mac (`macos-26`). That Mac has no camera, so the app inspects the
`board-*.png` test images through the same folder path a user would use, and the workflow takes a screenshot
of the window after each board. All results go to the `rfdetr-macos-coreml-results` branch.

The trained weights live in a private Roboflow workspace, and no secret is stored in this repository.
A manual run with `weights_from_link` set to true waits for two one-time download links (the weights and the
dataset export). The runner pushes an RSA public key to the `rfdetr-macos-coreml-channel` branch,
`ci/send_private_links.py` encrypts the links with that key, and only that runner can decrypt them. The links
are masked in the log, they expire, and the weights, the dataset and the Core ML packages never leave the runner.

If you fork the repository, you can instead add your own `ROBOFLOW_API_KEY` repository secret, and the
workflow downloads the weights and the dataset with `download_from_roboflow.py`. Without either, it runs the
same steps as a smoke test with the COCO-pretrained RF-DETR Small model and public sample images.
