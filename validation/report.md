55 test images. Detections above 0.5 are matched one to one (same class, IoU of 0.5 or more).
Machine: macOS-26.7.3-arm64-arm-64bit. Core ML runs with device='cpu'.

| Runtime | PyTorch boxes | Core ML boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- |
| Core ML FP32 | 110 | 110 | 110 | 1.0000 | 0.0000 | 0.00 |
| Core ML FP16 | 110 | 110 | 110 | 0.9608 | 0.0124 | 0.32 |

Accuracy against the ground truth (110 labeled defects).

| Runtime | mAP@50 | mAP@50:95 | Precision at 0.5 | Recall at 0.5 | Median ms (CI VM CPU) |
| --- | --- | --- | --- | --- | --- |
| PyTorch | 0.9591 | 0.5332 | 0.9636 | 0.9636 | 165.7 |
| Core ML FP32 | 0.9591 | 0.5332 | 0.9636 | 0.9636 | 97.5 |
| Core ML FP16 | 0.9596 | 0.5383 | 0.9636 | 0.9636 | 46.9 |

Median ms per image on this machine: PyTorch 165.7, Core ML FP32 97.5, Core ML FP16 46.9
