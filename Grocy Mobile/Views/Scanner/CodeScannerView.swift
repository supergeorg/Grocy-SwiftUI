////
////  CodeScannerView.swift
////  Grocy Mobile
////
////  Created by Georg Meißner on 08.11.25.
////

import AVFoundation
import SwiftUI
import Vision
import VisionKit

struct CodeResult: Hashable {
    var value: String
    var type: VNBarcodeSymbology? = nil
}

extension [MDProductBarcode] {
    /// The product barcode a scanned code belongs to. An EAN-13 code also matches a longer barcode that ends with it.
    func first(matching code: CodeResult) -> MDProductBarcode? {
        if code.type == .ean13 {
            return first(where: { $0.barcode.hasSuffix(code.value) })
        } else {
            return first(where: { $0.barcode == code.value })
        }
    }
}

#if os(iOS)
    @MainActor
    struct CodeScannerView: UIViewControllerRepresentable {
        @Binding var isPaused: Bool
        var onCodeFound: ((CodeResult) -> Void)?
        var onAuthorizationFailed: (() -> Void)?
        var symbologies: [VNBarcodeSymbology]
        var recognizeDates: Bool = false

        init(
            isPaused: Binding<Bool> = .constant(false),
            onCodeFound: ((CodeResult) -> Void)? = nil,
            onAuthorizationFailed: (() -> Void)? = nil,
            symbologies: [VNBarcodeSymbology]? = nil,
            recognizeDates: Bool = false
        ) {
            self._isPaused = isPaused
            self.onCodeFound = onCodeFound
            self.onAuthorizationFailed = onAuthorizationFailed
            if let symbologies {
                self.symbologies = symbologies
            } else {
                self.symbologies = getSavedCodeTypes()
            }
            self.recognizeDates = recognizeDates
        }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            var recognizedDataTypes: Set<DataScannerViewController.RecognizedDataType> = []
            if self.symbologies.count > 0 {
                recognizedDataTypes.insert(.barcode(symbologies: self.symbologies))
            }
            if self.recognizeDates == true {
                recognizedDataTypes.insert(.text(textContentType: .dateTimeDuration))
            }
            let scannerViewController = DataScannerViewController(
                recognizedDataTypes: recognizedDataTypes,
                qualityLevel: .balanced,
                recognizesMultipleItems: false,
                isHighFrameRateTrackingEnabled: false,
                isHighlightingEnabled: true,
            )

            scannerViewController.delegate = context.coordinator

            // Check authorization before starting
            Task {
                let authorized = await context.coordinator.checkCameraAuthorization()
                if authorized {
                    try? scannerViewController.startScanning()
                    // Zoom in on cameras that can't focus close up, so the barcode can be held farther away (#204).
                    if let zoomFactor = recommendedScannerZoomFactor(), zoomFactor > scannerViewController.zoomFactor {
                        scannerViewController.zoomFactor = min(
                            max(zoomFactor, scannerViewController.minZoomFactor),
                            scannerViewController.maxZoomFactor
                        )
                    }
                } else {
                    onAuthorizationFailed?()
                }
            }

            return scannerViewController
        }

        func updateUIViewController(
            _ uiViewController: DataScannerViewController,
            context: Context
        ) {
            if isPaused && uiViewController.isScanning {
                uiViewController.stopScanning()
            } else if !isPaused && !uiViewController.isScanning {
                try? uiViewController.startScanning()
            }
        }

        static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
            uiViewController.stopScanning()
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(self)
        }

        class Coordinator: NSObject, DataScannerViewControllerDelegate {
            var parent: CodeScannerView
            private var lastScanTime: Date = .distantPast
            private let debounceInterval: TimeInterval = 2.0

            init(_ parent: CodeScannerView) {
                self.parent = parent
            }

            func checkCameraAuthorization() async -> Bool {
                switch AVCaptureDevice.authorizationStatus(for: .video) {
                case .authorized:
                    return true
                case .notDetermined:
                    return await AVCaptureDevice.requestAccess(for: .video)
                case .denied, .restricted:
                    return false
                @unknown default:
                    return false
                }
            }

            func dataScanner(
                _ dataScanner: DataScannerViewController,
                didAdd addedItems: [RecognizedItem],
                allItems: [RecognizedItem]
            ) {
                let currentTime = Date()
                guard currentTime.timeIntervalSince(lastScanTime) >= debounceInterval else {
                    return  // Skip if not enough time has passed since last scan
                }

                // Handle the first usable item only, so a detection calls back and buzzes once.
                for item in addedItems {
                    let result: CodeResult
                    switch item {
                    case .barcode(let code):
                        guard let payload = code.payloadStringValue else { continue }
                        result = CodeResult(value: payload, type: code.observation.symbology)
                    case .text(let text):
                        result = CodeResult(value: text.transcript)
                    default:
                        GrocyLogger.debug("Ignoring a recognized item that is neither a barcode nor text.")
                        continue
                    }
                    guard let callback = parent.onCodeFound else { return }
                    lastScanTime = currentTime
                    playDetectionHaptic(on: dataScanner.view)
                    callback(result)
                    return
                }
            }

            /// A short haptic tap that tells the user the camera found something (barcode or due date), so they don't have
            /// to look at the screen. Shared by every scanner: barcode sheet, due date scanner and Quick Scan.
            private func playDetectionHaptic(on view: UIView) {
                let feedback = UINotificationFeedbackGenerator(view: view)
                feedback.notificationOccurred(.success)
            }
        }
    }
#endif
