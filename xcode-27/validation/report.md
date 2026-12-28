Threshold 0.5. Reference is PyTorch eager on macOS-27.0.1-arm64-arm-64bit.

| Image | Runtime | PyTorch boxes | Core ML boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| dog.png | Core ML FP32, CPU | 3 | 3 | 3 | 1.0000 | 0.0000 | 0.00 |
| dog.png | Core ML FP16 Neural Engine graph, CPU | 3 | 3 | 3 | 0.9890 | 0.0592 | 8.10 |
| dog.png | Core ML FP16 Neural Engine graph, auto | 3 | 3 | 3 | 0.9890 | 0.0592 | 8.10 |
| frame-grocery-store.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9958 | 0.0030 | 0.39 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9958 | 0.0030 | 0.39 |
| frame-market-square.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9905 | 0.0037 | 0.42 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9905 | 0.0037 | 0.42 |
| frame-people-walking.png | Core ML FP32, CPU | 15 | 15 | 15 | 1.0000 | 0.0000 | 0.00 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, CPU | 15 | 15 | 15 | 0.9953 | 0.0072 | 0.66 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, auto | 15 | 15 | 15 | 0.9953 | 0.0072 | 0.66 |
| frame-subway.png | Core ML FP32, CPU | 14 | 14 | 14 | 1.0000 | 0.0000 | 0.00 |
| frame-subway.png | Core ML FP16 Neural Engine graph, CPU | 14 | 14 | 14 | 0.9886 | 0.0135 | 3.14 |
| frame-subway.png | Core ML FP16 Neural Engine graph, auto | 14 | 14 | 14 | 0.9886 | 0.0135 | 3.14 |
| frame-vehicles.png | Core ML FP32, CPU | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, CPU | 5 | 5 | 5 | 0.9927 | 0.0039 | 0.45 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, auto | 5 | 5 | 5 | 0.9927 | 0.0039 | 0.45 |
| people-walking.png | Core ML FP32, CPU | 12 | 12 | 12 | 1.0000 | 0.0000 | 0.00 |
| people-walking.png | Core ML FP16 Neural Engine graph, CPU | 12 | 12 | 12 | 0.9910 | 0.0230 | 2.24 |
| people-walking.png | Core ML FP16 Neural Engine graph, auto | 12 | 12 | 12 | 0.9910 | 0.0230 | 2.24 |
