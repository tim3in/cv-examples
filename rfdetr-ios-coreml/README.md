# RF-DETR on iPhone with Core ML

An iOS app that runs [RF-DETR](https://rfdetr.roboflow.com/latest/) Nano on device with [Core ML](https://developer.apple.com/documentation/coreml).
It reads frames from the back camera, detects objects on the CPU and Neural Engine, and draws boxes, labels and per-class counts.
In the iOS Simulator, which has no camera, it plays a bundled sample video instead.

## Layout

| Path | What it does |
| --- | --- |
| `python/export_coreml.py` | Exports RF-DETR Nano with `model.export(format="coreml")`, following the [RF-DETR CoreML guide](https://rfdetr.roboflow.com/latest/exports/coreml/) |
| `python/validate_coreml.py` | macOS only. Compares Core ML detections with PyTorch on test images |
| `python/prepare_for_xcode.py` | Names the features `input`, `dets`, `labels` and stores class names and normalization in the model metadata |
| `python/check_swift_logic.py` | Runs a NumPy copy of the Swift preprocessing and decoding against the `rfdetr` helpers |
| `python/compare_selftest.py` | macOS only. Compares the app's self-test detections with Core ML and PyTorch in Python |
| `python/parity.py` | Box matching shared by the two comparison scripts |
| `ios/RFDETRLive` | SwiftUI app: camera capture, preprocessing, Core ML inference, decoding and drawing |
| `ios/project.yml` | [XcodeGen](https://github.com/yonaskolb/XcodeGen) spec for the Xcode project |
| `ci/` | Scripts used by `.github/workflows/rfdetr-ios-coreml.yml` to build and run the app in an iPhone simulator |

## Run it

```bash
pip install -r python/requirements.txt
python python/export_coreml.py --output-dir output
python python/prepare_for_xcode.py output/rfdetr-nano_fp16-ane.mlpackage ios/RFDETRLive/Models/RFDETRNano.mlpackage
cd ios && xcodegen generate && open RFDETRLive.xcodeproj
```

Pick your team under Signing & Capabilities, connect an iPhone and press Run.
For a fine-tuned model, pass `--weights path/to/checkpoint.pth` to `export_coreml.py`. The app reads class names from the model, so no Swift change is needed.

## Self-test

Launching the app with the `-selftest` argument runs RF-DETR on every bundled `selftest-*.png`, writes `Documents/selftest.json`,
and shows the first image with its boxes. `python/compare_selftest.py` checks that file against Python on the same images.

## CI results

The workflow pushes its logs, reports and Simulator screenshots to the `rfdetr-ios-coreml-results` branch.
