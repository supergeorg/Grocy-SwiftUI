//
//  RecipePreparationEditorView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 07.03.26.
//

internal import Combine
import InfomaniakRichHTMLEditor
import SwiftUI
import WebKit

#if os(iOS)
    import UIKit
#endif

struct RecipePreparationEditorView: View {
    @Binding var htmlContent: String
    /// The editor is shared by recipes ("Preparation") and equipment ("Notes").
    var title: LocalizedStringKey = "Preparation"
    @State private var temporaryHTML: String = ""
    @State private var selectedTab: TabSelection = .wysiwygEditor
    @Environment(\.dismiss) var dismiss

    enum TabSelection {
        case rawEditor
        case wysiwygEditor
        case preview
    }

    init(htmlContent: Binding<String>, title: LocalizedStringKey = "Preparation") {
        self._htmlContent = htmlContent
        self.title = title
        self._temporaryHTML = State(initialValue: htmlContent.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Top tab bar — stays visible above keyboard at all times
                Picker("Editor", selection: $selectedTab) {
                    Label("WYSIWYG", systemImage: MySymbols.richText)
                        .labelStyle(.titleAndIcon)
                        .tag(RecipePreparationEditorView.TabSelection.wysiwygEditor)
                    Label("HTML", systemImage: MySymbols.htmlCode)
                        .labelStyle(.titleAndIcon)
                        .tag(RecipePreparationEditorView.TabSelection.rawEditor)
                    Label("Preview", systemImage: MySymbols.preview)
                        .labelStyle(.titleAndIcon)
                        .tag(RecipePreparationEditorView.TabSelection.preview)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, Spacing.small)

                Divider()

                // Content area — switches between the three editor modes
                Group {
                    switch selectedTab {
                    case .wysiwygEditor:
                        WYSIWYGEditorView(htmlContent: $temporaryHTML)
                    case .rawEditor:
                        RawEditorView(htmlContent: $temporaryHTML)
                    case .preview:
                        PreviewTabView(html: $temporaryHTML)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle(title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) {
                        htmlContent = temporaryHTML
                        dismiss()
                    }
                }
            }
        }
        // The editor fills the sheet, which on the Mac needs a size to fill.
        .listSheetSize()
    }
}

// MARK: - WYSIWYG Editor View

struct WYSIWYGEditorView: View {
    @Binding var htmlContent: String
    @State private var bridge = RichHTMLEditorBridge()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLinkDialog = false
    /// The colors shown in the formatting bar instead of its buttons, if any.
    @State private var colorPalette: ColorTarget?
    @State private var linkURL: String = ""
    @State private var linkText: String = ""
    #if os(iOS)
        /// True while the keyboard is visible. Drives toolbar visibility.
        @State private var keyboardVisible: Bool = false
    #else
        /// macOS has no on-screen keyboard, the formatting bar is always shown.
        private let keyboardVisible: Bool = true
    #endif

    var body: some View {
        editor
            // The formatting bar attaches to the bottom safe area inset. On iOS,
            // SwiftUI lifts this inset when the keyboard appears, so the bar travels with the keyboard.
            // A bar of the navigation layer: the system draws the scroll edge effect under it (no hand-made `.bar`).
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if keyboardVisible {
                    GlassEffectContainer {
                        ScrollView(.horizontal, showsIndicators: false) {
                            formattingBar
                        }
                    }
                    .padding()
                    // Without an animation under Reduce Motion, so it appears without moving.
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            #if os(iOS)
                .onReceive(
                    NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
                ) { _ in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { keyboardVisible = true }
                }
                .onReceive(
                    NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
                ) { _ in
                    withAnimation(reduceMotion ? nil : .easeIn(duration: 0.2)) { keyboardVisible = false }
                }
            #endif
            .sheet(isPresented: $showLinkDialog) {
                LinkDialog(
                    linkURL: $linkURL,
                    linkText: $linkText,
                    isPresented: $showLinkDialog,
                    onInsert: {
                        if !linkURL.isEmpty {
                            bridge.addLink(
                                url: URL(string: linkURL) ?? URL(fileURLWithPath: ""),
                                text: linkText.isEmpty ? nil : linkText
                            )
                            linkURL = ""
                            linkText = ""
                            showLinkDialog = false
                        }
                    }
                )
            }
    }

    @ViewBuilder
    private var editor: some View {
        #if os(iOS)
            // The editor grows with its content and the native ScrollView scrolls it. SwiftUI's
            // scroll view handles keyboard avoidance itself (shrinking its frame, not the window),
            // so the tab bar above is unaffected, and the editor scrolls the caret into view.
            ScrollView(.vertical) {
                RichHTMLEditorRepresentable(html: $htmlContent, bridge: bridge)
                    .padding(.horizontal)
                    .frame(minHeight: Sizes.preparationEditorMinHeight)
                    .frame(maxWidth: .infinity)
            }
        #else
            // The web view scrolls its content itself on macOS.
            RichHTMLEditorRepresentable(html: $htmlContent, bridge: bridge)
                .padding(.horizontal)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }

    var formattingBar: some View {
        HStack(spacing: Spacing.small) {
            if let colorPalette {
                palette(for: colorPalette)
            } else {
                formattingButtons
            }
        }
    }

    @ViewBuilder
    private var formattingButtons: some View {
        #if os(iOS)
            FormattingButton("Hide keyboard", systemImage: MySymbols.dismissKeyboard, tint: .secondary) {
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }

            FormattingDivider()
        #endif

        FormattingButton("Bold", systemImage: MySymbols.formatBold, isSelected: bridge.formatting.hasBold) { bridge.bold() }
        FormattingButton("Italic", systemImage: MySymbols.formatItalic, isSelected: bridge.formatting.hasItalic) { bridge.italic() }
        FormattingButton("Underline", systemImage: MySymbols.formatUnderline, isSelected: bridge.formatting.hasUnderline) {
            bridge.underline()
        }
        FormattingButton("Strikethrough", systemImage: MySymbols.formatStrikethrough, isSelected: bridge.formatting.hasStrikethrough) {
            bridge.strikethrough()
        }

        FormattingDivider()

        FormattingButton("Bulleted list", systemImage: MySymbols.formatBulletList, isSelected: bridge.formatting.hasUnorderedList) {
            bridge.unorderedList()
        }
        FormattingButton("Numbered list", systemImage: MySymbols.formatNumberedList, isSelected: bridge.formatting.hasOrderedList) {
            bridge.orderedList()
        }

        FormattingDivider()

        FormattingButton("Align left", systemImage: MySymbols.formatAlignLeft, isSelected: bridge.formatting.textJustification == .left) {
            bridge.justify(.left)
        }
        FormattingButton("Center", systemImage: MySymbols.formatAlignCenter, isSelected: bridge.formatting.textJustification == .center) {
            bridge.justify(.center)
        }
        FormattingButton("Align right", systemImage: MySymbols.formatAlignRight, isSelected: bridge.formatting.textJustification == .right) {
            bridge.justify(.right)
        }
        FormattingButton("Justify", systemImage: MySymbols.formatJustify, isSelected: bridge.formatting.textJustification == .full) {
            bridge.justify(.full)
        }

        FormattingDivider()

        FormattingButton("Increase indent", systemImage: MySymbols.formatIndentIncrease) { bridge.indent() }
        FormattingButton("Decrease indent", systemImage: MySymbols.formatIndentDecrease) { bridge.outdent() }

        FormattingDivider()

        // The colors open a row of swatches in the bar itself. A color panel or popover would take the focus from the
        // editor, and with it the selection the color is for.
        FormattingButton("Text color", systemImage: MySymbols.formatTextColor, indicator: bridge.formatting.foregroundColor) {
            showPalette(.text)
        }
        FormattingButton("Highlight color", systemImage: MySymbols.formatHighlightColor, indicator: bridge.formatting.backgroundColor) {
            showPalette(.highlight)
        }

        FormattingDivider()

        FormattingButton("Insert link", systemImage: MySymbols.link, isSelected: bridge.formatting.hasLink) { showLinkDialog = true }

        FormattingDivider()

        FormattingButton("Undo", systemImage: MySymbols.editorUndo) { bridge.undo() }
        FormattingButton("Redo", systemImage: MySymbols.editorRedo) { bridge.redo() }
        FormattingButton("Clear formatting", systemImage: MySymbols.formatClear) { bridge.removeFormat() }
    }

    @ViewBuilder
    private func palette(for target: ColorTarget) -> some View {
        FormattingButton("Close colors", systemImage: MySymbols.closeColorPalette, tint: .secondary) { showPalette(nil) }

        FormattingDivider()

        switch target {
        case .text:
            // Removes the color: the text follows the appearance again (black in light mode, white in dark mode).
            FormattingButton("Automatic", systemImage: MySymbols.noColor) {
                bridge.removeForegroundColor()
                showPalette(nil)
            }
        case .highlight:
            FormattingButton("No highlight", systemImage: MySymbols.noColor) {
                bridge.setBackgroundColor(nil)
                showPalette(nil)
            }
        }
        ForEach(target.swatches) { swatch in
            FormattingButton(swatch.name, systemImage: MySymbols.colorSwatch, tint: Color(hex: swatch.hex)) {
                switch target {
                case .text: bridge.setForegroundColor(swatch.hex)
                case .highlight: bridge.setBackgroundColor(swatch.hex)
                }
                showPalette(nil)
            }
        }
    }

    private func showPalette(_ target: ColorTarget?) {
        withAnimation(reduceMotion ? nil : .smooth) { colorPalette = target }
    }
}

// MARK: - Colors

/// The colors the formatting bar offers: a few that can be read in light and in dark mode, like the swatches of Grocy's editor.
enum ColorTarget {
    case text
    case highlight

    struct Swatch: Identifiable {
        let name: LocalizedStringKey
        /// A CSS color, as the editor writes it into the HTML.
        let hex: String
        var id: String { hex }
    }

    var swatches: [Swatch] {
        switch self {
        case .text:
            [
                Swatch(name: "Black", hex: "#000000"),
                Swatch(name: "Red", hex: "#D32F2F"),
                Swatch(name: "Orange", hex: "#EF6C00"),
                Swatch(name: "Green", hex: "#2E7D32"),
                Swatch(name: "Blue", hex: "#1565C0"),
                Swatch(name: "Purple", hex: "#6A1B9A"),
                Swatch(name: "Gray", hex: "#757575"),
            ]
        case .highlight:
            [
                Swatch(name: "Yellow", hex: "#FFF176"),
                Swatch(name: "Orange", hex: "#FFCC80"),
                Swatch(name: "Green", hex: "#C5E1A5"),
                Swatch(name: "Blue", hex: "#B3E5FC"),
                Swatch(name: "Pink", hex: "#F8BBD0"),
            ]
        }
    }
}

extension Color {
    /// A color from a CSS hex color (`#RRGGBB`), as the formatting bar's swatches use them.
    fileprivate init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

// MARK: - Formatting Bar Controls

/// A button of the formatting bar: a symbol on a circle of interactive glass, all of the same size, tinted while its
/// formatting is active. A color bar under the symbol shows the selection's color.
private struct FormattingButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var isSelected = false
    var indicator: Color?
    /// The symbol's color.
    var tint: Color = .primary
    let action: () -> Void

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        isSelected: Bool = false,
        indicator: Color? = nil,
        tint: Color = .primary,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.indicator = indicator
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.callout.weight(.semibold))
                .foregroundStyle(tint)
                // The same square for every symbol, so all buttons are circles of one size.
                .frame(width: Sizes.formattingSymbol, height: Sizes.formattingSymbol)
                .overlay(alignment: .bottom) {
                    if let indicator {
                        Capsule()
                            .fill(indicator)
                            .frame(height: Sizes.colorIndicatorHeight)
                            .offset(y: Sizes.colorIndicatorHeight)
                    }
                }
                .frame(width: Sizes.minimumHitTarget, height: Sizes.minimumHitTarget)
                .contentShape(.circle)
        }
        // Interactive glass on the button itself instead of the `.glass` button style: on the Mac that style draws a gray
        // bordered button, while this is the light glass of the floating bar on every platform. `interactive()` gives the
        // press feedback.
        .buttonStyle(.plain)
        .glassEffect(isSelected ? .regular.tint(Color.accentColor.opacity(0.3)).interactive() : .regular.interactive(), in: .circle)
        .accessibilityLabel(Text(title))
        // The tint isn't visible to VoiceOver, so the active formatting is told as the selected state.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .macHelp(title)
    }
}

private struct FormattingDivider: View {
    var body: some View {
        Divider()
            .frame(height: Sizes.toolbarDividerHeight)
    }
}

// MARK: - RichHTMLEditor Representable

/// Hosts the `RichHTMLEditorView` (a `UIView` on iOS, an `NSView` on macOS).
struct RichHTMLEditorRepresentable {
    @Binding var html: String
    let bridge: RichHTMLEditorBridge

    private func makeEditor() -> RichHTMLEditorView {
        bridge.onHTMLChange = { newHTML in html = newHTML }
        return bridge.makeEditor(html: html)
    }

    private func updateEditor() {
        bridge.onHTMLChange = { newHTML in html = newHTML }
        bridge.update(html: html)
    }
}

#if os(iOS)
    extension RichHTMLEditorRepresentable: UIViewRepresentable {
        func makeUIView(context: Context) -> RichHTMLEditorView { makeEditor() }

        func updateUIView(_ uiView: RichHTMLEditorView, context: Context) { updateEditor() }

        /// As tall as its content, so the surrounding scroll view scrolls it.
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: RichHTMLEditorView, context: Context) -> CGSize? {
            proposal.replacingUnspecifiedDimensions(by: uiView.intrinsicContentSize)
        }
    }
#else
    extension RichHTMLEditorRepresentable: NSViewRepresentable {
        func makeNSView(context: Context) -> RichHTMLEditorView {
            let editor = makeEditor()
            // The editor's intrinsic height is its content's, which SwiftUI otherwise keeps as the least height: a long text made
            // the view taller than the window and pushed the mode picker and the text's beginning out of sight.
            editor.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
            editor.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return editor
        }

        func updateNSView(_ nsView: RichHTMLEditorView, context: Context) { updateEditor() }

        /// Fills the offered space, the web view scrolls its content.
        func sizeThatFits(_ proposal: ProposedViewSize, nsView: RichHTMLEditorView, context: Context) -> CGSize? {
            proposal.replacingUnspecifiedDimensions(
                by: CGSize(width: Sizes.preparationEditorMinHeight, height: Sizes.preparationEditorMinHeight)
            )
        }
    }
#endif

// MARK: - RichHTMLEditor Bridge

/// The formatting of the selected text, as shown by the formatting bar.
struct EditorFormatting: Equatable {
    var hasBold = false
    var hasItalic = false
    var hasUnderline = false
    var hasStrikethrough = false
    var hasOrderedList = false
    var hasUnorderedList = false
    var hasLink = false
    var textJustification: TextJustification?
    var foregroundColor: Color?
    var backgroundColor: Color?

    init() {}

    init(_ attributes: UITextAttributes) {
        hasBold = attributes.hasBold
        hasItalic = attributes.hasItalic
        hasUnderline = attributes.hasUnderline
        hasStrikethrough = attributes.hasStrikeThrough
        hasOrderedList = attributes.hasOrderedList
        hasUnorderedList = attributes.hasUnorderedList
        hasLink = attributes.hasLink
        textJustification = attributes.textJustification
        foregroundColor = attributes.foregroundColor.map { Color($0) }
        backgroundColor = attributes.backgroundColor.map { Color($0) }
    }
}

/// Owns the editor, syncs its HTML with SwiftUI and runs the formatting commands.
@Observable
final class RichHTMLEditorBridge: RichHTMLEditorViewDelegate {
    /// Only replaced when the formatting changed, so moving the caret doesn't redraw the formatting bar.
    private(set) var formatting = EditorFormatting()

    @ObservationIgnored private(set) var editor: RichHTMLEditorView?
    @ObservationIgnored var onHTMLChange: ((String) -> Void)?
    /// The HTML the editor has, as far as SwiftUI knows: what it was given or last reported.
    /// The editor's own `html` only changes once its web view reported back, so it can't be used to detect outside changes.
    @ObservationIgnored private var knownHTML: String?

    /// Makes the empty space below the text editable too.
    private static let editorCSS = """
        #swift-rich-html-editor { min-height: 100vh; box-sizing: border-box; }
        """

    func makeEditor(html: String) -> RichHTMLEditorView {
        let editor = RichHTMLEditorView()
        editor.delegate = self
        editor.injectAdditionalCSS(Self.editorCSS)
        editor.html = html
        knownHTML = html
        self.editor = editor
        return editor
    }

    /// Passes changes made outside the editor (e.g. in the HTML tab) to it. Changes it reported itself aren't sent back,
    /// that would reset the caret while typing.
    func update(html: String) {
        guard html != knownHTML else { return }
        knownHTML = html
        editor?.html = html
    }

    // MARK: - RichHTMLEditorViewDelegate

    func richHTMLEditorViewDidLoad(_ richHTMLEditorView: RichHTMLEditorView) {
        #if os(macOS)
            // AppKit declares `NSView.window` `unowned(unsafe)`. Safe here: the view is in its window while it loads.
            unsafe richHTMLEditorView.window?.makeFirstResponder(richHTMLEditorView.webView)
        #endif
        _ = richHTMLEditorView.becomeFirstResponder()
    }

    func richHTMLEditorViewDidChange(_ richHTMLEditorView: RichHTMLEditorView) {
        let newHTML = richHTMLEditorView.html
        guard newHTML != knownHTML else { return }
        knownHTML = newHTML
        onHTMLChange?(newHTML)
    }

    func richHTMLEditorView(_ richHTMLEditorView: RichHTMLEditorView, selectedTextAttributesDidChange textAttributes: UITextAttributes) {
        let newFormatting = EditorFormatting(textAttributes)
        if newFormatting != formatting {
            formatting = newFormatting
        }
    }

    // MARK: - Commands
    // The editor reports the new formatting after each command.

    func bold() { editor?.bold() }
    func italic() { editor?.italic() }
    func underline() { editor?.underline() }
    func strikethrough() { editor?.strikethrough() }
    func orderedList() { editor?.orderedList() }
    func unorderedList() { editor?.unorderedList() }
    func indent() { editor?.indent() }
    func outdent() { editor?.outdent() }
    func undo() { editor?.undo() }
    func redo() { editor?.redo() }
    func removeFormat() { editor?.removeFormat() }
    func justify(_ alignment: TextJustification) { editor?.justify(alignment) }
    /// Sets the text color of the selection, a CSS color.
    func setForegroundColor(_ color: String) { execCommand("foreColor", argument: color) }
    /// Sets the highlight of the selection, a CSS color, or removes it.
    func setBackgroundColor(_ color: String?) { execCommand("backColor", argument: color ?? "transparent") }
    func addLink(url: URL, text: String?) { editor?.addLink(url: url, text: text) }

    /// Removes the text color of the selection. There's no editing command for it: the selection gets a color only used
    /// here, whose elements are then unwrapped. Where the text is inside an element with a color of its own, the text gets
    /// `color: initial` instead, the appearance's text color.
    func removeForegroundColor() {
        guard let webView = editor?.webView else { return }
        let marker = "#010203"
        let script = """
            document.execCommand('foreColor', false, '\(marker)');
            const root = document.getElementById('swift-rich-html-editor') || document.body;
            const marked = [...root.querySelectorAll('font[color], [style*="color"]')].filter(element =>
                (element.getAttribute('color') || '').toLowerCase() === '\(marker)' || element.style.color === 'rgb(1, 2, 3)');
            for (const element of marked) {
                let colored = false;
                for (let parent = element.parentElement; parent && parent !== root; parent = parent.parentElement) {
                    if (parent.hasAttribute('color') || parent.style.color) { colored = true; break; }
                }
                if (colored) {
                    const span = document.createElement('span');
                    span.style.color = 'initial';
                    span.append(...element.childNodes);
                    element.replaceWith(span);
                } else {
                    element.replaceWith(...element.childNodes);
                }
            }
            root.querySelectorAll('[style=""]').forEach(element => element.removeAttribute('style'));
            root.normalize();
            """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// Runs an editing command with a CSS color. The editor's own color commands take a `PlatformColor` and drop colors
    /// whose components aren't RGB, such as black and white on the Mac, so the colors didn't change there.
    private func execCommand(_ command: String, argument: String) {
        guard let webView = editor?.webView else { return }
        let script = "document.execCommand('\(command)', false, '\(argument)');"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
}

// MARK: - Raw Editor View with Formatting Toolbar
struct RawEditorView: View {
    @Binding var htmlContent: String

    var body: some View {
        TextEditor(text: $htmlContent)
            .font(.system(.body, design: .monospaced))
            #if os(iOS)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Button {
                            UIApplication.shared.sendAction(
                                #selector(UIResponder.resignFirstResponder),
                                to: nil,
                                from: nil,
                                for: nil
                            )
                        } label: {
                            Image(systemName: MySymbols.dismissKeyboard)
                        }
                        .accessibilityLabel(Text("Hide keyboard"))
                        .macHelp("Hide keyboard")
                        .tint(.secondary)
                        Spacer()
                    }
                }
            #endif
    }
}

// MARK: - Link Dialog Sheet
struct LinkDialog: View {
    @Binding var linkURL: String
    @Binding var linkText: String
    @Binding var isPresented: Bool
    var onInsert: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Link Details") {
                    TextField("URL", text: $linkURL)
                        #if os(iOS)
                            .keyboardType(.URL)
                        #endif
                    TextField("Link Text", text: $linkText)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Insert Link")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        onInsert()
                    } label: {
                        Label("Insert", systemImage: MySymbols.link)
                    }
                    .disabled(linkURL.isEmpty || linkText.isEmpty)
                }
            }
        }
    }
}

// MARK: - Preview Tab
struct PreviewTabView: View {
    @Binding var html: String

    var body: some View {
        // The preview is as tall as its content.
        ScrollView {
            HTMLPreviewView(htmlContent: $html)
                .padding(.horizontal)
        }
    }
}

#Preview {
    @Previewable @State var previewHTML =
        "<h1>Lorem ipsum</h1><p>Lorem ipsum <b>dolor sit</b> amet, consetetur sadipscing elitr, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna aliquyam erat, sed diam voluptua. At vero eos et accusam et justo duo dolores et ea rebum. Stet clita kasd gubergren, no sea takimata sanctus est Lorem ipsum dolor sit amet. Lorem ipsum dolor sit amet, consetetur <span style=\"background-color:rgb(255,255,0);\">sadipscing elitr</span>, sed diam nonumy eirmod tempor invidunt ut labore et dolore magna aliquyam erat, sed diam voluptua.</p><ul><li>At vero eos et accusam et justo duo dolores et ea rebum.</li><li>Stet clita kasd gubergren, no sea takimata sanctus est Lorem ipsum dolor sit amet.</li></ul><h1>Lorem ipsum</h1><p>Lorem ipsum <b>dolor sit</b> amet, consetetur \nsadipscing elitr, sed diam nonumy eirmod tempor invidunt ut labore et \ndolore magna aliquyam erat, sed diam voluptua. At vero eos et accusam et\n justo duo dolores et ea rebum. Stet clita kasd gubergren, no sea \ntakimata sanctus est Lorem ipsum dolor sit amet. Lorem ipsum dolor sit \namet, consetetur <span style=\"background-color:rgb(255,255,0);\">sadipscing elitr</span>,\n sed diam nonumy eirmod tempor invidunt ut labore et dolore magna \naliquyam erat, sed diam voluptua. At vero eos et accusam et justo duo \ndolores et ea rebum. Stet clita kasd gubergren, no sea takimata sanctus \nest Lorem ipsum dolor sit amet.</p>"

    return RecipePreparationEditorView(htmlContent: $previewHTML)
}
