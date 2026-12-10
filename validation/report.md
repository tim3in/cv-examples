Threshold 0.5. Reference is PyTorch eager on macOS-26.7.2-arm64-arm-64bit.

| Image | Runtime | PyTorch boxes | Core ML boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| dog.png | Core ML FP32, CPU | 3 | 3 | 3 | 1.0000 | 0.0000 | 0.00 |
| dog.png | Core ML FP16 Neural Engine graph, CPU | 3 | 3 | 3 | 0.9936 | 0.0243 | 1.55 |
| dog.png | Core ML FP16 Neural Engine graph, auto | 3 | 3 | 3 | 0.9936 | 0.0243 | 1.55 |
| frame-grocery-store.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9959 | 0.0001 | 0.24 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9959 | 0.0001 | 0.24 |
| frame-market-square.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9926 | 0.0055 | 0.46 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9926 | 0.0055 | 0.46 |
| frame-people-walking.png | Core ML FP32, CPU | 15 | 15 | 15 | 1.0000 | 0.0000 | 0.00 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, CPU | 15 | 15 | 15 | 0.9961 | 0.0110 | 0.65 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, auto | 15 | 15 | 15 | 0.9961 | 0.0110 | 0.65 |
| frame-subway.png | Core ML FP32, CPU | 14 | 14 | 14 | 1.0000 | 0.0000 | 0.00 |
| frame-subway.png | Core ML FP16 Neural Engine graph, CPU | 14 | 14 | 14 | 0.9913 | 0.0091 | 3.03 |
| frame-subway.png | Core ML FP16 Neural Engine graph, auto | 14 | 14 | 14 | 0.9913 | 0.0091 | 3.03 |
| frame-vehicles.png | Core ML FP32, CPU | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, CPU | 5 | 5 | 5 | 0.9905 | 0.0026 | 0.40 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, auto | 5 | 5 | 5 | 0.9905 | 0.0026 | 0.40 |
| people-walking.png | Core ML FP32, CPU | 12 | 12 | 12 | 1.0000 | 0.0000 | 0.00 |
| people-walking.png | Core ML FP16 Neural Engine graph, CPU | 12 | 11 | 11 | 0.9926 | 0.0590 | 0.53 |
| people-walking.png | Core ML FP16 Neural Engine graph, auto | 12 | 11 | 11 | 0.9926 | 0.0590 | 0.53 |
