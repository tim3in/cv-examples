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

Fixes from the review:

| Check | Result | Seen |
| --- | --- | --- |
| Review slider moved onto the fail threshold: the thresholds stay 0.05 apart | pass | review 0.50, fail 0.55 |
| Fail slider moved onto the review threshold: the thresholds stay 0.05 apart | pass | review 0.25, fail 0.30 |
| board-01.png: defects kept at the 0.1 floor match Python Core ML at 0.1 | pass | 1 matched, Python 1, Swift 1 |
| Review threshold 0.9: the board shows only the defects above 0.9 | pass | 0 shown, 0 expected |
| Review threshold lowered to 0.3: the defects above 0.3 show at once | pass | 1 shown, 1 expected |
| Lowering the review threshold does not run the model again | pass | new model run: False |
| Verdicts at review 0.9 / fail 0.95, review 0.3 / fail 0.95 and review 0.3 / fail 0.5 | pass | PASS, REVIEW, FAIL (expected PASS, REVIEW, FAIL) |
| Next Board on the last picked file keeps the last file | pass | index 1 -> 1 |
| Next Board and Advance automatically log no board after the last file | pass | boards logged 17 -> 17 |
| Next Board is turned off on the last file | pass | enabled: False |
| A video frame was on screen before the source change | pass | True |
| A source change clears the board on screen | pass | True |
| Inspect Board right after a source change logs nothing | pass | logged: False |
| After the source change the new image is on screen and no video frame shows up | pass | board-04.png, video frame seen: False |
| Export CSV onto the log file itself keeps the log | pass | lines 19 -> 19 |
| Export CSV to a new file writes an exact copy | pass | True |
| The self-test writes its own log, and the normal log gets none of its rows | pass | folder PCBInspector-selftest, rows in the normal log 0 |
| Pass rate is passed / inspected | pass | 0.0556 = 1 / 18 |

Failures: none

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
