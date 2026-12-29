# PCB Inspector: RF-DETR in a native macOS app with Core ML

A SwiftUI app for macOS that finds defects on bare printed circuit boards with a fine-tuned
[RF-DETR](https://rfdetr.roboflow.com/1.13.1/) Small model running in [Core ML](https://developer.apple.com/documentation/coreml).
It reads a USB camera, a video file, picked image files or a folder of board images, draws every defect and gives
each board a PASS, REVIEW or FAIL result. Image files are logged as soon as they are analyzed, and camera and video
boards are logged with Inspect Board. Every logged board gets a row in a CSV file, with an evidence image for each
logged board that does not pass.

The model is the RF-DETR Small model trained on Roboflow for the
[PCB Defect Detection](https://universe.roboflow.com/tim-4ijf0/pcb-defect-detection-kfj7u) dataset
(version 3, classes `missing_hole`, `mouse_bite` and `open_circuit`, CC BY 4.0).

## Folders

| Path | What it holds |
| --- | --- |
| `python/download_from_roboflow.py` | Downloads `weights.pt` and the dataset version with the Roboflow Python SDK |
| `python/export_coreml.py` | Exports FP32 and FP16 `.mlpackage` files with `model.export(format="coreml")` |
| `python/prepare_test_images.py` | Turns the test split into PNG files with ground truth, picks the app's sample boards and writes a test video of three of them on a conveyor |
| `python/validate_coreml.py` | Compares Core ML with PyTorch on the test split, and both with the ground truth |
| `python/prepare_for_xcode.py` | Names the features `input`, `dets` and `labels` and adds class names to the metadata |
| `python/check_swift_logic.py` | Checks the Swift resize and decode loops against rfdetr's helpers |
| `python/compare_selftest.py` | Compares the app's own detections and input tensor with Python |
| `macos/` | The SwiftUI app and its XcodeGen spec |
| `ci/` | The blog post's code blocks and the scripts of `.github/workflows/rfdetr-macos-coreml.yml` |

## Run it on your Mac

Requirements: a Mac with Apple silicon and macOS Tahoe 26.2 or a later macOS 26 release (for Xcode 26.6),
Xcode 26.6, Python 3.12, Homebrew and the private API key of the Roboflow workspace that holds the trained model.
The app targets macOS 14.0. These are the commands of the blog post, in order. Run them in one terminal.

```bash
git clone --branch rfdetr-macos-coreml https://github.com/tim3in/cv-examples.git
cd cv-examples/rfdetr-macos-coreml
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r python/requirements.txt
brew install xcodegen

# Step 1. Weights and dataset from Roboflow
export ROBOFLOW_API_KEY="YOUR_API_KEY"
python python/download_from_roboflow.py --project pcb-defect-detection-kfj7u --version 3 --output roboflow-assets

# Step 2. Core ML export, then Core ML against PyTorch and the test labels
python python/export_coreml.py --weights roboflow-assets/weights.pt --output-dir output
python python/prepare_test_images.py --dataset roboflow-assets/dataset --test-dir ci-assets/test_images \
    --app-dir macos/PCBInspector/SelfTest --app-count 8
python python/validate_coreml.py --images ci-assets/test_images --weights roboflow-assets/weights.pt \
    --class-map ci-assets/test_images/class_map.json --packages output --output ci-output/validation

# Step 3. The model for Xcode
python python/prepare_for_xcode.py output/rfdetr-small_fp32.mlpackage \
    macos/PCBInspector/Models/PCBDefectDetector.mlpackage --class-map ci-assets/test_images/class_map.json

# Step 8. Build and open the app
cd macos
xcodegen generate
xcodebuild -project PCBInspector.xcodeproj -scheme PCBInspector -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
cd ..
open macos/build/Build/Products/Release/PCBInspector.app
```

Pick a camera, or open image files, a folder of board images or a video from the toolbar. Use your own
project ID and version to run the app on your own defect classes.

`python/requirements.txt` pins the versions the post was tested with (rfdetr 1.13.1, PyTorch 2.15.0,
coremltools 9.0), and `python/constraints.txt` pins every other package of that setup. The export and
`validate_coreml.py` load the PyTorch model with `device="cpu"`, so they run the same way on every Mac.

### Optional checks of the Swift code

These checks are not part of the post. They compare the Swift preprocessing, decoding and detections with
Python, and the self-test also checks the fixes from the review of the post. The self-test writes to
`Documents/PCBInspector-selftest` in the app's container, apart from the normal inspection log.

```bash
python python/check_swift_logic.py --package output/rfdetr-small_fp32.mlpackage \
    --class-map ci-assets/test_images/class_map.json
macos/build/Build/Products/Release/PCBInspector.app/Contents/MacOS/PCBInspector \
    -selftest YES -computeUnits cpuAndGPU -NSTreatUnknownArgumentsAsOpen NO
python python/compare_selftest.py \
    --swift ~/Library/Containers/com.roboflow.examples.PCBInspector/Data/Documents/PCBInspector-selftest/ci/selftest.json \
    --images macos/PCBInspector/SelfTest --package output/rfdetr-small_fp32.mlpackage \
    --weights roboflow-assets/weights.pt --class-map ci-assets/test_images/class_map.json --output ci-output/selftest
```

### Class IDs

The trained checkpoint of this dataset predicts the category IDs of its COCO export. That export keeps
ID 0 for the dataset's group name, so the defect classes are 1 `missing_hole`, 2 `mouse_bite` and
3 `open_circuit`. The exporter's sidecar numbers the class names from 0. `prepare_test_images.py` writes the
dataset's map to `class_map.json`, and the checks and `prepare_for_xcode.py` use it with `--class-map`.
Without it, every label in the app is shifted by one class.

## How CI tests the blog post

The workflow tests the post itself on a Mac with an Apple M1 (a virtual machine with 3 cores and 7 GB of RAM),
macOS 26.7.3 and Xcode 26.6, the `macos-26` label in the workflow file.

1. `ci/run_tutorial.py` runs every code block of the post in order, from `ci/tutorial_blocks.json`
   (exported from the post), the same way a reader would: it clones this branch, and every bash block runs
   in one shell session. The Roboflow docs snippet of Step 1 runs with its placeholders filled in.
2. The app runs its self-test while `ci/run_app.sh` takes a screenshot of the window after each step.
3. Checks beyond the post: `ci/check_validation.py` fails the job when the FP32 package does not match every
   PyTorch detection of Step 2 or their mAP@50 differs. `check_swift_logic.py` and `compare_selftest.py` compare
   the Swift preprocessing, decoding and detections with Python, and judge the fixes from the review of the post
   (`fix-checks.json`):
   the threshold sliders, the board on screen when the review threshold moves, the end of an image list, a
   source change, the CSV export, the self-test log folder and the pass rate. Any mismatch fails the job.
4. An instrumented build of the app runs the same self-test twice. The second launch starts with the inspection
   log of the first, as after a restart of the app, and must add its rows under the same header.
   `ci/check_tutorial_lines.py` checks every excerpt of the post against its file and reports whether each Python
   line (coverage.py) and Swift line (the code regions of `llvm-cov export`) ran, which packages pip installed,
   and which `project.yml` values ended up in the built app.

That Mac has no camera. The self-test plays `inspection-line.mp4`, a 1280 x 720 video of three sample boards on a
conveyor, through `VideoSource` and the same path as camera frames. The boards move at 30 frames per second and stand
still at 2, so the test covers both a frame that arrives late and one that arrives early. It pauses on each board, logs it with Inspect
Board and saves the analyzed frame for `compare_selftest.py`. The third board runs with the square inspection area
turned off. The lines that open a physical camera cannot run there. All results go to the
`rfdetr-macos-coreml-results` branch.

The trained weights live in a private Roboflow workspace, and no secret is stored in this repository. A manual
run waits for the Roboflow access on the `rfdetr-macos-coreml-channel` branch: the runner pushes an RSA public
key, `ci/send_private_links.py` encrypts a short-lived API key (or one-time download links) with that key, and
only that runner can decrypt it. The values are masked in the log and removed from the pushed log files, and
the weights, the dataset and the Core ML packages never leave the runner. If you fork the repository, you can
add your own `ROBOFLOW_API_KEY` repository secret instead.
