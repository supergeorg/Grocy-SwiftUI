//
//  DueDateScanner.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 19.02.26.
//

import SwiftUI

/// A button that reads a due date from the package with the camera. Only on iOS: VisionKit's data scanner doesn't exist on
/// macOS, so the Mac shows no button.
struct DueDateScanner: View {
    @Binding var dueDate: Date

    @State private var isScanPaused: Bool = true
    @State private var showDateScanner: Bool = false
    @State private var isTorchOn: Bool = false
    func handleDateScan(result: CodeResult) {
        self.showDateScanner = false

        if let foundDate = result.value.asDate {
            self.dueDate = foundDate
        }
    }

    var body: some View {
        #if os(iOS)
            Button(
                action: {
                    showDateScanner.toggle()
                },
                label: {
                    Image(systemName: MySymbols.scanDate)
                }
            )
            .accessibilityLabel(Text("Scan due date"))
            .macHelp("Scan due date")
            .sheet(
                isPresented: $showDateScanner,
                content: {
                    // Like the barcode scanner sheet: a visible way out (not only the swipe down) and the torch.
                    NavigationStack {
                        CodeScannerView(isPaused: $isScanPaused, onCodeFound: self.handleDateScan, symbologies: [], recognizeDates: true)
                            .ignoresSafeArea()
                            .navigationTitle("Scan due date")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button(role: .close) {
                                        showDateScanner = false
                                    }
                                }
                                ToolbarSpacer(.fixed, placement: .topBarLeading)
                                ToolbarItem(placement: .topBarLeading) {
                                    TorchButton(isTorchOn: $isTorchOn)
                                }
                            }
                            .onAppear { isScanPaused = false }
                            .onDisappear { isScanPaused = true }
                            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                                isScanPaused = true
                            }
                            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                                isScanPaused = false
                            }
                    }
                }
            )
        #endif
    }
}
