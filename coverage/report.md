Excerpts in the post: 22. Lines shown: 415.
Executable Python and Swift lines: 303, ran: 281, partly ran: 10, did not run: 12. Lines not found in their file: 0.

## [1] # python/requirements.txt  (python/requirements.txt)
- line 1: installed 1.13.1: `rfdetr[coreml]==1.13.1`
- line 2: installed 0.33.2: `supervision>=0.29.0`
- line 3: installed 1.7.5: `roboflow>=1.7.5`
- line 4: installed 19.0.2: `av>=15.1`

## [4] # download_from_roboflow.py (main part)  (python/download_from_roboflow.py)
5 of 5 executable lines ran.

## [7] # export_coreml.py (main part)  (python/export_coreml.py)
3 of 3 executable lines ran.

## [11] # validate_coreml.py (main part)  (python/validate_coreml.py)
18 of 18 executable lines ran.

## [16] # macos/project.yml (target part)  (macos/project.yml)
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

## [17] # prepare_for_xcode.py (main part)  (python/prepare_for_xcode.py)
18 of 18 executable lines ran.

## [20] // CameraSource.swift  (macos/PCBInspector/CameraSource.swift)
5 of 6 executable lines ran.
- line 13: partly ran (`{ CameraInfo(id: $0.uniqueID, name: $0.localizedName) }` did not run): `).devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }`

## [21] // CameraSource.swift (configure part)  (macos/PCBInspector/CameraSource.swift)
0 of 10 executable lines ran.
- line 72: did not run: `guard let camera = AVCaptureDevice(uniqueID: deviceID),`
- line 73: did not run: `let cameraInput = try? AVCaptureDeviceInput(device: camera),`
- line 74: did not run: `session.canAddInput(cameraInput) else {`
- line 75: did not run: `onError?("The camera could not be opened.")`
- line 76: did not run: `return`
- line 78: did not run: `session.addInput(cameraInput)`
- line 80: did not run: `let videoOutput = AVCaptureVideoDataOutput()`
- line 81: did not run: `videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]`
- line 83: did not run: `videoOutput.alwaysDiscardsLateVideoFrames = true`
- line 84: did not run: `videoOutput.setSampleBufferDelegate(self, queue: frameQueue)`

## [22] // VideoSource.swift (opening the file)  (macos/PCBInspector/VideoSource.swift)
6 of 6 executable lines ran.

## [23] // VideoSource.swift (playback part)  (macos/PCBInspector/VideoSource.swift)
19 of 19 executable lines ran.

## [24] // InspectionViewModel.swift (video input)  (macos/PCBInspector/InspectionViewModel.swift)
22 of 22 executable lines ran.

## [25] // InspectionPipeline.swift  (macos/PCBInspector/InspectionPipeline.swift)
12 of 13 executable lines ran.
- line 107: partly ran (`{ return }` did not run): `guard let image else { return }`

## [26] // InspectionViewModel.swift (image files)  (macos/PCBInspector/InspectionViewModel.swift)
16 of 16 executable lines ran.

## [27] // ImageFiles.swift  (macos/PCBInspector/ImageFiles.swift)
19 of 23 executable lines ran.
- line 34: partly ran (`{ return nil }` did not run): `guard let buffer else { return nil }`
- line 38: partly ran (`nil` did not run): `let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }`
- line 39: partly ran (`CGColorSpace(name: CGColorSpace.sRGB)!` did not run): `?? CGColorSpace(name: CGColorSpace.sRGB)!`
- line 48: partly ran (`{ return nil }` did not run): `else { return nil }`

## [31] // RFDETRDetector.swift (preprocessing part)  (macos/PCBInspector/RFDETRDetector.swift)
36 of 37 executable lines ran.
- line 163: partly ran (`{ return }` did not run): `guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }`

## [32] // RFDETRDetector.swift (decoding part)  (macos/PCBInspector/RFDETRDetector.swift)
32 of 33 executable lines ran.
- line 239: partly ran (`"class \(classId)"` did not run): `let label = classNames.isEmpty ? "class \(classId)" : classNames[classId]`

## [35] // Detection.swift  (macos/PCBInspector/Detection.swift)
7 of 7 executable lines ran.

## [36] // InspectionLog.swift (part)  (macos/PCBInspector/InspectionLog.swift)
16 of 16 executable lines ran.

## [39] // DetectionOverlay.swift  (macos/PCBInspector/DetectionOverlay.swift)
10 of 10 executable lines ran.

## [40] // DetectionOverlay.swift (drawing part)  (macos/PCBInspector/DetectionOverlay.swift)
24 of 24 executable lines ran.

## [41] // ComputePlan.swift (reading the plan)  (macos/PCBInspector/ComputePlan.swift)
9 of 11 executable lines ran.
- line 76: partly ran (`{ return nil }` did not run): `let main = program.functions["main"] else { return nil }`
- line 88: partly ran (`0` did not run): `weights[index] += plan.estimatedCost(of: operation)?.weight ?? 0`

## [42] // ComputePlan.swift (device slots)  (macos/PCBInspector/ComputePlan.swift)
4 of 6 executable lines ran.
- line 68: did not run: `case .neuralEngine: return 2`
- line 69: did not run: `@unknown default: return 0`

