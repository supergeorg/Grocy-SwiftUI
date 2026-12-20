//
//  HTMLPreview.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 22.03.26.
//

import SwiftUI
import WebKit

enum WebColorScheme: String, CaseIterable {
    case light = "Light"
    case system = "System"
    case dark = "Dark"

    var icon: String {
        switch self {
        case .dark: return MySymbols.darkMode
        case .light: return MySymbols.lightMode
        case .system: return MySymbols.systemDarkMode
        }
    }
}

/// Renders HTML (recipe preparation, equipment notes) in a web view that is as tall as its content,
/// so it scrolls with the surrounding list instead of inside a box of its own.
struct HTMLPreviewView: View {
    @Binding var htmlContent: String
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.openURL) private var openURL

    /// The height until the content has been measured.
    var minHeight: CGFloat = 300
    var showControlBar: Bool = true
    var minFontScale: Double = 0.5
    var maxFontScale: Double = 2.0

    @State private var controller = HTMLPreviewController()
    @State private var contentHeight: CGFloat?
    @State private var viewWidth: CGFloat = 0
    @State private var fontScale: Double = 1.0
    @State private var webColorScheme: WebColorScheme = .system

    /// The height of the document's content. `scrollHeight` never gets smaller than the view, so it can't be used to shrink it.
    private static let measureScript = "return Math.ceil(document.documentElement.getBoundingClientRect().height);"

    private var activeIsDark: Bool {
        switch webColorScheme {
        case .light: return false
        case .dark: return true
        case .system: return systemColorScheme == .dark
        }
    }

    /// Changes that need the content to be measured again, after the web view laid it out.
    private struct LayoutKey: Equatable {
        var width: CGFloat
        var fontScale: Double
    }

    var body: some View {
        VStack(spacing: 0) {
            if showControlBar {
                controlBar
            }

            webView
                .frame(height: contentHeight ?? minHeight)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .onAppear {
            #if os(macOS)
                HTMLPreviewScrollForwarding.install()
            #endif
            if !controller.hasContent {
                loadContent()
            }
        }
        .onChange(of: htmlContent) {
            loadContent()
        }
        // Switching the appearance only changes the color scheme of the loaded document instead of loading it again.
        .onChange(of: activeIsDark) {
            applyColorScheme()
        }
        // Live updates while the slider is dragged.
        .onChange(of: fontScale) {
            applyFontScale()
        }
        .onChange(of: controller.finishedLoads) {
            Task {
                await makeTextColorsReadable()
                await measureContentHeight()
            }
        }
        // Debounced: a window resize or a slider drag measures once, after it settled.
        .task(id: LayoutKey(width: viewWidth, fontScale: fontScale)) {
            guard contentHeight != nil, (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
            await measureContentHeight()
        }
    }

    private var webView: some View {
        HTMLPreviewWebView(controller: controller, openURL: openURL)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                viewWidth = newWidth
            }
    }

    // MARK: - Web view

    private func loadContent() {
        controller.load(html: preparedHTML(htmlContent))
    }

    /// Adds the color scheme, the font scale and responsive styles, so the first layout is already the right one.
    private func preparedHTML(_ raw: String) -> String {
        let scheme = activeIsDark ? "dark" : "light"
        let injection = """
            <meta name="color-scheme" content="\(scheme)">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                html { font-size: \(Int(fontScale * 100))%; color-scheme: \(scheme); }
                body { overflow-x: hidden !important; word-wrap: break-word; }
                img, video, pre, table { max-width: 100%; }
                \(ReadableTextColors.css)
            </style>
            """
        // Without a doctype, the document is rendered in quirks mode, where it fills the whole view and can't be measured.
        let doctype = raw.range(of: "<!doctype", options: .caseInsensitive) == nil ? "<!DOCTYPE html>" : ""
        if let range = raw.range(of: "<head>", options: .caseInsensitive) {
            var result = raw
            result.insert(contentsOf: injection, at: range.upperBound)
            return doctype + result
        }
        return doctype + injection + raw
    }

    private func applyColorScheme() {
        let scheme = activeIsDark ? "dark" : "light"
        let script = """
            document.documentElement.style.colorScheme = '\(scheme)';
            document.querySelector('meta[name="color-scheme"]')?.setAttribute('content', '\(scheme)');
            """
        run(script + ReadableTextColors.script(isDark: activeIsDark))
    }

    private func applyFontScale() {
        run("document.documentElement.style.fontSize = '\(Int(fontScale * 100))%';")
    }

    /// Runs a script on the loaded document. While the page loads, it already uses the current settings (see `preparedHTML`).
    private func run(_ script: String) {
        guard !controller.isLoading else { return }
        Task { _ = try? await controller.callJavaScript(script) }
    }

    /// Text pasted with colors that can't be read in the current appearance gets a readable one (see `ReadableTextColors`).
    private func makeTextColorsReadable() async {
        guard !controller.isLoading else { return }
        _ = try? await controller.callJavaScript(ReadableTextColors.script(isDark: activeIsDark))
    }

    private func measureContentHeight() async {
        guard !controller.isLoading,
            let result = try? await controller.callJavaScript(Self.measureScript),
            let height = (result as? NSNumber)?.doubleValue, height > 0
        else { return }
        let newHeight = CGFloat(height)
        if contentHeight != newHeight {
            contentHeight = newHeight
        }
    }

    // MARK: - Control Bar

    private var controlBar: some View {
        VStack(spacing: Spacing.small) {
            // Line 1: Appearance picker + scale percentage
            // No glass: the bar is part of the content (a list or form row), and glass belongs to the navigation layer.
            Group {
                HStack(spacing: Spacing.medium) {
                    Picker("Appearance", selection: $webColorScheme) {
                        ForEach(WebColorScheme.allCases, id: \.self) { scheme in
                            // A name for VoiceOver, the symbol on screen.
                            Label(LocalizedStringKey(scheme.rawValue), systemImage: scheme.icon)
                                .labelStyle(.iconOnly)
                                .tag(scheme)
                        }
                    }
                    .pickerStyle(.segmented)

                    Spacer()

                    // Tapping the percentage resets it: a real button, for VoiceOver, Voice Control and the keyboard.
                    Button {
                        withAnimation(.smooth) { fontScale = 1.0 }
                    } label: {
                        Text(fontScale, format: .percent)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()  // Prevents wrapping
                    }
                    .accessibilityHint(Text("Resets the text size to \(1.0, format: .percent)."))
                    .macHelp("Reset text size")
                }
                .padding(.vertical, Spacing.xxSmall)
            }

            // Line 2: Smaller → Slider → Larger
            Group {
                HStack(spacing: Spacing.medium) {
                    Button {
                        fontScale = max(minFontScale, (fontScale - 0.1).rounded(toPlaces: 1))
                    } label: {
                        Image(systemName: MySymbols.fontSizeDecrease)
                            .frame(width: Sizes.minimumHitTarget, height: Sizes.minimumHitTarget)
                    }
                    .accessibilityLabel(Text("Smaller text"))
                    .macHelp("Smaller text")
                    .background(.fill.tertiary, in: .circle)
                    .disabled(fontScale <= minFontScale)

                    Slider(value: $fontScale, in: minFontScale...maxFontScale, step: 0.1)

                    Button {
                        fontScale = min(maxFontScale, (fontScale + 0.1).rounded(toPlaces: 1))
                    } label: {
                        Image(systemName: MySymbols.fontSizeIncrease)
                            .frame(width: Sizes.minimumHitTarget, height: Sizes.minimumHitTarget)
                    }
                    .accessibilityLabel(Text("Larger text"))
                    .macHelp("Larger text")
                    .background(.fill.tertiary, in: .circle)
                    .disabled(fontScale >= maxFontScale)
                }
                .padding(.vertical, Spacing.xxSmall)
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, Spacing.small)
    }
}

// MARK: - Web view

/// The content of a preview and its web view. The preview's settings and measurements go to the web view through it.
///
/// The preview doesn't use SwiftUI's `WebView` and `WebPage`: a `WebPage` can only be shown by one `WebView`, and SwiftUI can
/// make a second platform view for the same view, for example when a Form on the Mac lays out a row that scrolls into view.
/// That stopped the app. Here every platform view has a web view of its own, and the latest one is used.
@Observable
private final class HTMLPreviewController {
    private static let blank = URL(string: "about:blank")

    /// Counts the finished loads, so the preview measures its content after each one.
    private(set) var finishedLoads = 0
    @ObservationIgnored private(set) var isLoading = false
    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var html: String?

    var hasContent: Bool { html != nil }

    func attach(_ webView: WKWebView) {
        self.webView = webView
        if let html {
            isLoading = true
            webView.loadHTMLString(html, baseURL: Self.blank)
        }
    }

    func load(html: String) {
        self.html = html
        guard let webView else { return }
        isLoading = true
        webView.loadHTMLString(html, baseURL: Self.blank)
    }

    /// Runs a script as the body of a function, so it can `return` a value. It runs in the app's own script world,
    /// so it also works while the content's scripts are turned off.
    func callJavaScript(_ script: String) async throws -> Any? {
        guard let webView else { return nil }
        return try await webView.callAsyncJavaScript(script, contentWorld: .defaultClient)
    }

    func didFinishLoading(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        isLoading = false
        finishedLoads += 1
    }
}

private struct HTMLPreviewWebView {
    var controller: HTMLPreviewController
    var openURL: OpenURLAction

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, openURL: openURL)
    }

    private func makeWebView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The content is only displayed. Scripts in it don't run; the app's own calls still work.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        #if os(macOS)
            configuration.applicationNameForUserAgent = HTMLPreviewScrollForwarding.applicationName
        #endif
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        #if os(macOS)
            webView.allowsMagnification = false
        #else
            webView.scrollView.alwaysBounceVertical = false
            webView.scrollView.alwaysBounceHorizontal = false
        #endif
        controller.attach(webView)
        return webView
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let controller: HTMLPreviewController
        var openURL: OpenURLAction

        init(controller: HTMLPreviewController, openURL: OpenURLAction) {
            self.controller = controller
            self.openURL = openURL
        }

        /// Opens tapped links in the browser instead of replacing the displayed content.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
                return .allow
            }
            openURL(url)
            return .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
            controller.didFinishLoading(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
            controller.didFinishLoading(webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
            controller.didFinishLoading(webView)
        }
    }
}

#if os(macOS)
    extension HTMLPreviewWebView: NSViewRepresentable {
        func makeNSView(context: Context) -> WKWebView {
            makeWebView(context: context)
        }

        func updateNSView(_ webView: WKWebView, context: Context) {
            context.coordinator.openURL = openURL
        }
    }
#else
    extension HTMLPreviewWebView: UIViewRepresentable {
        func makeUIView(context: Context) -> WKWebView {
            makeWebView(context: context)
        }

        func updateUIView(_ webView: WKWebView, context: Context) {
            context.coordinator.openURL = openURL
        }
    }
#endif

#if os(macOS)
    /// On the Mac, a web view keeps the scrolling of the mouse and the trackpad while the pointer is over it, even when it has
    /// nothing to scroll, so the list around a preparation or a note stopped scrolling there. The previews are as tall as their
    /// content, so their scrolling goes to the scroll view around them instead. The rich text editor's web view isn't touched:
    /// the previews are told apart by the application name in their user agent.
    private enum HTMLPreviewScrollForwarding {
        static let applicationName = "GrocyMobilePreview"
        private static var monitor: Any?

        static func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                // Local monitors run on the main thread.
                let forwarded = MainActor.assumeIsolated {
                    guard let scrollView = enclosingScrollView(ofPreviewAt: event) else { return false }
                    scrollView.scrollWheel(with: event)
                    return true
                }
                return forwarded ? nil : event
            }
        }

        private static func enclosingScrollView(ofPreviewAt event: NSEvent) -> NSScrollView? {
            var view = event.window?.contentView?.hitTest(event.locationInWindow)
            while let current = view, !(current is WKWebView) {
                // AppKit declares `superview` unowned(unsafe). The view hierarchy is walked synchronously on the main
                // thread while the views exist, so the references are valid here.
                view = unsafe current.superview
            }
            guard let webView = view as? WKWebView, webView.configuration.applicationNameForUserAgent == applicationName else { return nil }
            return webView.enclosingScrollView
        }
    }
#endif

// MARK: - Extensions

extension Double {
    fileprivate func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}

// MARK: - Preview

#Preview {
    @Previewable @State var htmlContent: String =
        "<h1>Lorem ipsum</h1><p>Lorem ipsum <b>dolor sit</b> amet, consetetur sadipscing elitr, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna aliquyam erat, sed diam voluptua. At vero eos et accusam et justo duo dolores et ea rebum. Stet clita kasd gubergren, no sea takimata sanctus est Lorem ipsum dolor sit amet. Lorem ipsum dolor sit amet, consetetur <span style=\"background-color:rgb(255,255,0);\">sadipscing elitr</span>, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna aliquyam erat, sed diam voluptua.</p><ul><li>At vero eos et accusam et justo duo dolores et ea rebum.</li><li>Stet clita kasd gubergren, no sea takimata sanctus est Lorem ipsum dolor sit amet.</li></ul><h1>Lorem ipsum</h1><p>Lorem ipsum <b>dolor sit</b> amet, consetetur \nsadipscing elitr, sed diam nonumy eirmod tempor invidunt ut labore et \ndolore magna aliquyam erat, sed diam voluptua. At vero eos et accusam et\n justo duo dolores et ea rebum. Stet clita kasd gubergren, no sea \ntakimata sanctus est Lorem ipsum dolor sit amet. Lorem ipsum dolor sit \namet, consetetur <span style=\"background-color:rgb(255,255,0);\">sadipscing elitr</span>,\n sed diam nonumy eirmod tempor invidunt ut labore et dolore magna \naliquyam erat, sed diam voluptua. At vero eos et accusam et justo duo \ndolores et ea rebum. Stet clita kasd gubergren, no sea takimata sanctus \nest Lorem ipsum dolor sit amet.</p>"

    ScrollView {
        HTMLPreviewView(htmlContent: $htmlContent)
            .padding(.horizontal)
    }
}
