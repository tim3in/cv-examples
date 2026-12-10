Threshold 0.5. Swift results come from the app running in the iOS Simulator.

| Image | Reference | Reference boxes | Swift boxes | Matched | Mean IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| selftest-1-dog.png | Python Core ML (same package) | 3 | 3 | 3 | 0.9958 | 0.0155 | 1.58 |
| selftest-1-dog.png | PyTorch eager | 3 | 3 | 3 | 0.9936 | 0.0214 | 1.52 |
| selftest-2-vehicles.png | Python Core ML (same package) | 5 | 5 | 5 | 0.9780 | 0.0191 | 2.03 |
| selftest-2-vehicles.png | PyTorch eager | 5 | 5 | 5 | 0.9796 | 0.0181 | 1.63 |
| selftest-3-people-walking.png | Python Core ML (same package) | 11 | 12 | 11 | 0.9951 | 0.0456 | 0.66 |
| selftest-3-people-walking.png | PyTorch eager | 12 | 12 | 12 | 0.9929 | 0.0134 | 0.53 |
