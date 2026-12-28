# RF-DETR on iPhone with Core ML

An iOS app that runs [RF-DETR](https://rfdetr.roboflow.com/latest/) Nano on the live camera with [Core ML](https://developer.apple.com/documentation/coreml).
It draws a box, a class name and a confidence score for each object. The iOS Simulator has no camera, so there the app plays a sample video.

## Run it

You need a Mac with Apple silicon, Xcode 26 or later and Python 3.12 for Apple silicon (arm64).

```bash
git clone --depth 1 --branch rfdetr-ios-coreml https://github.com/tim3in/cv-examples.git
cd cv-examples/rfdetr-ios-coreml
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r python/requirements.txt

python python/export_coreml.py      # RF-DETR Nano as a Core ML package
python python/make_demo_video.py    # sample clip for the Simulator
open ios/RFDETRLive.xcodeproj
```

- **Simulator:** choose an iPhone simulator in Xcode and press Run.
- **iPhone:** connect and pair an iPhone with iOS 17 or later, and turn on Developer Mode. Under Signing & Capabilities, choose your team and enter your own bundle identifier. Press Run and allow the camera.

## Files

| Path | Purpose |
| --- | --- |
| `python/export_coreml.py` | Exports RF-DETR Nano with the options from the [RF-DETR Core ML guide](https://rfdetr.roboflow.com/latest/exports/coreml/) |
| `python/prepare_for_xcode.py` | Names the model input and outputs, and stores the class names in the package. The export script calls it |
| `python/make_demo_video.py` | Makes the sample clip for the Simulator |
| `ios/RFDETRLive/CameraSource.swift` | Reads frames from the back camera |
| `ios/RFDETRLive/RFDETRDetector.swift` | Runs the Core ML model on a frame and decodes the detections |
| `ios/RFDETRLive/DetectionOverlay.swift` | Draws the boxes and labels |

## Tests

The workflow in `.github/workflows/rfdetr-ios-coreml.yml` runs the steps above on a GitHub-hosted Mac and saves its logs, reports and Simulator screenshots to the `rfdetr-ios-coreml-results` branch.

| Path | Purpose |
| --- | --- |
| `python/check_swift_logic.py` | Compares a NumPy copy of the Swift preprocessing and decoding with `rfdetr` |
| `python/validate_coreml.py` | Compares Core ML detections with PyTorch |
| `python/compare_selftest.py` | Compares the detections of the Swift app with Python. The app writes them when it starts with the `-selftest` argument |
| `ci/` | Makes the test images, runs the app in a simulator and takes the screenshots |
