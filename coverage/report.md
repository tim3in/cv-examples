Excerpts in the post: 13. Lines shown: 196.
Executable Python and Swift lines: 121, ran: 118, partly ran: 3, did not run: 0. Lines not found in their file: 0.

## [3] # export_coreml.py (main part)  (python/export_coreml.py)
3 of 3 executable lines ran.

## [6] # macos/project.yml (target part)  (macos/project.yml)
- line 18: found in the built app: `type: application`
- line 19: found in the built app: `platform: macOS`
- line 21: found in the built app: `- path: PCBInspector`
- line 23: found in the built app: `path: Info.plist`
- line 25: found in the built app: `CFBundleDisplayName: PCB Inspector`
- line 27: found in the built app: `NSCameraUsageDescription: PCB Inspector reads the camera to find defects on circuit boards. Frames are analyzed on this Mac and never leave it.`
- line 29: found in the built app: `path: PCBInspector/PCBInspector.entitlements`
- line 31: found in the built app: `com.apple.security.app-sandbox: true`
- line 32: found in the built app: `com.apple.security.device.camera: true`
- line 33: found in the built app: `com.apple.security.files.user-selected.read-write: true`
- line 36: found in the built app: `PRODUCT_BUNDLE_IDENTIFIER: com.roboflow.examples.PCBInspector`
- line 38: found in the built app: `ENABLE_HARDENED_RUNTIME: "YES"`

## [8] // CameraSource.swift  (macos/PCBInspector/CameraSource.swift)
5 of 6 executable lines ran.
- line 13: partly ran (`{ CameraInfo(id: $0.uniqueID, name: $0.localizedName) }` did not run): `).devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }`

## [9] // VideoSource.swift (playback part)  (macos/PCBInspector/VideoSource.swift)
17 of 17 executable lines ran.

## [10] // InspectionPipeline.swift (inspection area)  (macos/PCBInspector/InspectionPipeline.swift)
3 of 3 executable lines ran.

## [11] // InspectionViewModel.swift (image files)  (macos/PCBInspector/InspectionViewModel.swift)
13 of 13 executable lines ran.

## [12] // RFDETRDetector.swift (preprocessing part)  (macos/PCBInspector/RFDETRDetector.swift)
14 of 14 executable lines ran.

## [13] // RFDETRDetector.swift (decoding part)  (macos/PCBInspector/RFDETRDetector.swift)
15 of 15 executable lines ran.

## [14] // Detection.swift  (macos/PCBInspector/Detection.swift)
7 of 7 executable lines ran.

## [15] // InspectionViewModel.swift (thresholds)  (macos/PCBInspector/InspectionViewModel.swift)
13 of 13 executable lines ran.

## [17] // InspectionLog.swift (part)  (macos/PCBInspector/InspectionLog.swift)
9 of 9 executable lines ran.

## [18] // DetectionOverlay.swift  (macos/PCBInspector/DetectionOverlay.swift)
10 of 10 executable lines ran.

## [19] // ComputePlan.swift (reading the plan)  (macos/PCBInspector/ComputePlan.swift)
9 of 11 executable lines ran.
- line 73: partly ran (`{ return nil }` did not run): `let main = program.functions["main"] else { return nil }`
- line 85: partly ran (`0` did not run): `weights[index] += plan.estimatedCost(of: operation)?.weight ?? 0`

