Threshold 0.5. Swift results come from the app running in the iOS Simulator.

| Image | Reference | Reference boxes | Swift boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| selftest-1-dog.png | Python Core ML (same package) | 3 | 3 | 3 | 0.9853 | 0.0835 | 7.19 |
| selftest-1-dog.png | PyTorch eager | 3 | 3 | 3 | 0.9927 | 0.0242 | 1.82 |
| selftest-2-vehicles.png | Python Core ML (same package) | 5 | 5 | 5 | 0.9906 | 0.0413 | 0.37 |
| selftest-2-vehicles.png | PyTorch eager | 5 | 5 | 5 | 0.9872 | 0.0408 | 0.39 |
| selftest-3-people-walking.png | Python Core ML (same package) | 12 | 12 | 12 | 0.9918 | 0.0052 | 2.57 |
| selftest-3-people-walking.png | PyTorch eager | 12 | 12 | 12 | 0.9930 | 0.0201 | 0.45 |
