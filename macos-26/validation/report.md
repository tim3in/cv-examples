Threshold 0.5. Reference is PyTorch eager on macOS-26.7.3-arm64-arm-64bit.

| Image | Runtime | PyTorch boxes | Core ML boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| dog.png | Core ML FP32, CPU | 3 | 3 | 3 | 1.0000 | 0.0000 | 0.00 |
| dog.png | Core ML FP16 Neural Engine graph, CPU | 3 | 3 | 3 | 0.9890 | 0.0351 | 7.47 |
| dog.png | Core ML FP16 Neural Engine graph, auto | 3 | 3 | 3 | 0.9890 | 0.0351 | 7.47 |
| frame-grocery-store.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9971 | 0.0011 | 0.23 |
| frame-grocery-store.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9971 | 0.0011 | 0.23 |
| frame-market-square.png | Core ML FP32, CPU | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, CPU | 1 | 1 | 1 | 0.9930 | 0.0000 | 0.34 |
| frame-market-square.png | Core ML FP16 Neural Engine graph, auto | 1 | 1 | 1 | 0.9930 | 0.0000 | 0.34 |
| frame-people-walking.png | Core ML FP32, CPU | 15 | 15 | 15 | 1.0000 | 0.0000 | 0.00 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, CPU | 15 | 15 | 15 | 0.9952 | 0.0062 | 0.62 |
| frame-people-walking.png | Core ML FP16 Neural Engine graph, auto | 15 | 15 | 15 | 0.9952 | 0.0062 | 0.62 |
| frame-subway.png | Core ML FP32, CPU | 14 | 14 | 14 | 1.0000 | 0.0000 | 0.00 |
| frame-subway.png | Core ML FP16 Neural Engine graph, CPU | 14 | 14 | 14 | 0.9877 | 0.0096 | 3.89 |
| frame-subway.png | Core ML FP16 Neural Engine graph, auto | 14 | 14 | 14 | 0.9877 | 0.0096 | 3.89 |
| frame-vehicles.png | Core ML FP32, CPU | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, CPU | 5 | 5 | 5 | 0.9892 | 0.0055 | 0.35 |
| frame-vehicles.png | Core ML FP16 Neural Engine graph, auto | 5 | 5 | 5 | 0.9892 | 0.0055 | 0.35 |
| people-walking.png | Core ML FP32, CPU | 12 | 12 | 12 | 1.0000 | 0.0000 | 0.00 |
| people-walking.png | Core ML FP16 Neural Engine graph, CPU | 12 | 12 | 12 | 0.9913 | 0.0308 | 2.57 |
| people-walking.png | Core ML FP16 Neural Engine graph, auto | 12 | 12 | 12 | 0.9913 | 0.0308 | 2.57 |
