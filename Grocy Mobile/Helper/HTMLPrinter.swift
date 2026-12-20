//
//  HTMLPrinter.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import WebKit

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// Prints an HTML document with the system's print panel: the shopping list and recipe prints, like Grocy's print views.
///
/// The document is laid out by an off-screen web view, so WebKit paginates it and the print panel shows its preview.
/// JavaScript is off: the document holds the household's own HTML (list notes, recipe preparations), never scripts.
@MainActor
final class HTMLPrinter: NSObject, WKNavigationDelegate {
    enum PrintError: LocalizedError {
        case loadingFailed(Error)
        case noWindow

        var errorDescription: String? {
            switch self {
            case .loadingFailed(let error):
                return error.localizedDescription
            case .noWindow:
                return String(localized: "There's no window to show the print panel in.")
            }
        }
    }

    /// How long the print panel takes to close after it reported its result.
    private static let panelClosingDuration: Duration = .milliseconds(400)

    /// The printer of the print in progress, kept alive until the print panel closes.
    private static var current: HTMLPrinter?

    private let webView: WKWebView
    private var loadContinuation: CheckedContinuation<Void, Error>?
    #if os(macOS)
        private var printContinuation: CheckedContinuation<Bool, Never>?
    #endif

    private init(pageSize: CGSize) {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        webView = WKWebView(frame: CGRect(origin: .zero, size: pageSize), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    /// Shows the print panel for the document. Returns whether it was printed (or saved as PDF), not cancelled.
    /// `willShowPanel` is called once the document is laid out, right before the panel appears, so the caller
    /// can end the progress it shows while the document is prepared.
    @discardableResult
    static func print(html: String, jobName: String, willShowPanel: () -> Void = {}) async throws -> Bool {
        let printer = HTMLPrinter(pageSize: Sizes.printPageSize)
        current = printer
        defer { current = nil }
        try await printer.load(html: html)
        willShowPanel()
        let printed = try await printer.showPrintPanel(jobName: jobName)
        // The panel reports its result while it's still closing. Waiting until it's gone lets the caller dismiss the
        // sheet it was shown from: a sheet with the panel still attached (Mac) or on top (iOS) doesn't close.
        try? await Task.sleep(for: panelClosingDuration)
        return printed
    }

    private func load(html: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            loadContinuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        // Prints are on white: pasted light text gets a readable color. The script runs in the app's own world,
        // so it also works while the content's scripts are turned off.
        _ = try? await webView.callAsyncJavaScript(ReadableTextColors.script(isDark: false), contentWorld: .defaultClient)
    }

    private func finishLoading(_ error: Error?) {
        guard let continuation = loadContinuation else { return }
        loadContinuation = nil
        if let error {
            continuation.resume(throwing: PrintError.loadingFailed(error))
        } else {
            continuation.resume()
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoading(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishLoading(error)
    }

    // MARK: Print panel

    #if os(iOS)
        private func showPrintPanel(jobName: String) async throws -> Bool {
            let printInfo = UIPrintInfo.printInfo()
            printInfo.outputType = .general
            printInfo.jobName = jobName

            let formatter = webView.viewPrintFormatter()
            let margin = Sizes.printPageMargin
            formatter.perPageContentInsets = UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)

            let controller = UIPrintInteractionController.shared
            controller.printInfo = printInfo
            controller.printFormatter = formatter
            return await withCheckedContinuation { continuation in
                controller.present(animated: true) { _, completed, error in
                    if let error {
                        GrocyLogger.error("Printing \(jobName) failed. \(error)")
                    }
                    continuation.resume(returning: completed)
                }
            }
        }
    #elseif os(macOS)
        private func showPrintPanel(jobName: String) async throws -> Bool {
            guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { throw PrintError.noWindow }

            let printInfo = NSPrintInfo()
            let margin = Sizes.printPageMargin
            printInfo.topMargin = margin
            printInfo.bottomMargin = margin
            printInfo.leftMargin = margin
            printInfo.rightMargin = margin
            printInfo.horizontalPagination = .fit
            printInfo.verticalPagination = .automatic
            printInfo.isVerticallyCentered = false

            let operation = webView.printOperation(with: printInfo)
            operation.jobTitle = jobName
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            // An off-screen web view's print operation draws empty pages until its view has a size.
            operation.view?.frame = webView.bounds

            return await withCheckedContinuation { continuation in
                printContinuation = continuation
                // AppKit's sheet API takes an untyped `contextInfo` pointer. Safe here: we pass nil and never read it.
                unsafe operation.runModal(
                    for: window,
                    delegate: self,
                    didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil
                )
            }
        }

        @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
            printContinuation?.resume(returning: success)
            printContinuation = nil
        }
    #endif
}
