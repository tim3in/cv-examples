Swift results come from the macOS app (cpuAndGPU).

| Threshold | Reference | Reference boxes | Swift boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.5 | Python Core ML (same package) | 16 | 16 | 16 | 1.0000 | 0.0000 | 0.00 |
| 0.5 | PyTorch eager | 16 | 16 | 16 | 1.0000 | 0.0000 | 0.00 |
| 0.3 | Python Core ML (same package) | 16 | 16 | 16 | 1.0000 | 0.0000 | 0.00 |
| 0.3 | PyTorch eager | 16 | 16 | 16 | 1.0000 | 0.0000 | 0.00 |


Threshold 0 on board-01.png: num_select 300. Python kept 300 pairs, 299 of them with a class name. Swift kept 299 pairs with a class name. Max score difference 0.0000.

Video inspection-line.mp4 (30 frames/s):

| Video frame | Board | Time | Inspection area | Python boxes | Swift boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| video-01.png | board-01.png | 0:04.0 | 280, 0, 720 x 720 | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| video-02.png | board-05.png | 0:11.0 | 280, 0, 720 x 720 | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| video-03.png | board-08.png | 0:18.0 | 0, 0, 1280 x 720 | 4 | 4 | 4 | 1.0000 | 0.0000 | 0.00 |

| Image | Threshold | Reference | Reference boxes | Swift boxes | Matched | Lowest IoU | Max score diff | Max box diff (px) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| board-01.png | 0.5 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-01.png | 0.5 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-02.png | 0.5 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-02.png | 0.5 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-03.png | 0.5 | Python Core ML (same package) | 2 | 2 | 2 | 1.0000 | 0.0000 | 0.00 |
| board-03.png | 0.5 | PyTorch eager | 2 | 2 | 2 | 1.0000 | 0.0000 | 0.00 |
| board-04.png | 0.5 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-04.png | 0.5 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-05.png | 0.5 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-05.png | 0.5 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-06.png | 0.5 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-06.png | 0.5 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-07.png | 0.5 | Python Core ML (same package) | 4 | 4 | 4 | 1.0000 | 0.0000 | 0.00 |
| board-07.png | 0.5 | PyTorch eager | 4 | 4 | 4 | 1.0000 | 0.0000 | 0.00 |
| board-08.png | 0.5 | Python Core ML (same package) | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| board-08.png | 0.5 | PyTorch eager | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| board-01.png | 0.3 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-01.png | 0.3 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-02.png | 0.3 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-02.png | 0.3 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-03.png | 0.3 | Python Core ML (same package) | 2 | 2 | 2 | 1.0000 | 0.0000 | 0.00 |
| board-03.png | 0.3 | PyTorch eager | 2 | 2 | 2 | 1.0000 | 0.0000 | 0.00 |
| board-04.png | 0.3 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-04.png | 0.3 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-05.png | 0.3 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-05.png | 0.3 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-06.png | 0.3 | Python Core ML (same package) | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-06.png | 0.3 | PyTorch eager | 1 | 1 | 1 | 1.0000 | 0.0000 | 0.00 |
| board-07.png | 0.3 | Python Core ML (same package) | 4 | 4 | 4 | 1.0000 | 0.0000 | 0.00 |
| board-07.png | 0.3 | PyTorch eager | 4 | 4 | 4 | 1.0000 | 0.0000 | 0.00 |
| board-08.png | 0.3 | Python Core ML (same package) | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
| board-08.png | 0.3 | PyTorch eager | 5 | 5 | 5 | 1.0000 | 0.0000 | 0.00 |
