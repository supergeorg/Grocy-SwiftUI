//
//  ServerProfileFormView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.25.
//

import AVFoundation
import SwiftData
import SwiftUI
import Vision

struct ListElementRow: View {
    @Bindable var header: LoginCustomHeader

    var body: some View {
        HStack {
            TextField("Name", text: $header.headerName)
                .autocorrectionDisabled(true)
            Text(":")
            TextField("Value", text: $header.headerValue)
                .autocorrectionDisabled(true)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
        }
    }
}

// Sent to the first responder, the field that is being edited, with the length of the text after the cursor. The field's own
// cursor can't be used for that: a paste reports the new text before it moves the cursor.
#if os(iOS)
    extension UITextField {
        @objc fileprivate func removeWhitespace(_ lengthAfterCursor: NSNumber) {
            let address = ServerURL.withoutWhitespace(text ?? "")
            text = address
            moveCursor(lengthAfterCursor: lengthAfterCursor.intValue)
            // A paste moves the cursor to the start of the new text after this.
            Task {
                if text == address {
                    moveCursor(lengthAfterCursor: lengthAfterCursor.intValue)
                }
            }
        }

        private func moveCursor(lengthAfterCursor: Int) {
            if let cursor = position(from: endOfDocument, offset: -lengthAfterCursor) {
                selectedTextRange = textRange(from: cursor, to: cursor)
            }
        }
    }
#elseif os(macOS)
    /// The field editor, which holds the text of the field that is being edited.
    extension NSTextView {
        @objc fileprivate func removeWhitespace(_ lengthAfterCursor: NSNumber) {
            string = ServerURL.withoutWhitespace(string)
            setSelectedRange(NSRange(location: max(0, string.utf16.count - lengthAfterCursor.intValue), length: 0))
        }
    }
#endif

struct ServerProfileFormView: View {
    @Environment(\.profileModelContext) private var profileModelContext
    @Environment(\.dismiss) private var dismiss

    @State private var serverProfile: ServerProfile
    @AppStorage("selectedServerProfileID") private var selectedServerProfileID: UUID?
    var isEditing: Bool = false

    init(serverProfile: ServerProfile? = nil) {
        if serverProfile != nil {
            isEditing = true
        }
        self.serverProfile = serverProfile ?? ServerProfile()
    }

    /// The address without spaces. The URL keyboard has no space bar, but pasting, dictation and a hardware keyboard can add them.
    ///
    /// They're removed while the address is set and not in `onChange`, which SwiftUI runs only once per frame: it skipped the
    /// next text after a removed space. The field removes them itself, because SwiftUI doesn't update it when the address
    /// stays the same.
    private var serverAddress: Binding<String> {
        Binding {
            serverProfile.grocyServerURL
        } set: { newAddress in
            let oldAddress = serverProfile.grocyServerURL
            let address = ServerURL.withoutWhitespace(newAddress)
            if oldAddress != address {
                serverProfile.grocyServerURL = address
            }
            if address != newAddress {
                let lengthAfterCursor = NSNumber(value: ServerURL.lengthAfterEdit(from: oldAddress, to: newAddress))
                #if os(iOS)
                    UIApplication.shared.sendAction(#selector(UITextField.removeWhitespace), to: nil, from: lengthAfterCursor, for: nil)
                #elseif os(macOS)
                    NSApplication.shared.sendAction(#selector(NSTextView.removeWhitespace), to: nil, from: lengthAfterCursor)
                #endif
            }
        }
    }

    var selectedServerProfile: ServerProfile? {
        guard let selectedServerProfileID = selectedServerProfileID else { return nil }
        let descriptor = FetchDescriptor<ServerProfile>(predicate: #Predicate<ServerProfile> { $0.id == selectedServerProfileID })
        return (try? profileModelContext?.fetch(descriptor))?.first
    }

    #if os(iOS)
        @Environment(\.verticalSizeClass) var verticalSizeClass: UserInterfaceSizeClass?
        @Environment(\.horizontalSizeClass) var horizontalSizeClass: UserInterfaceSizeClass?

        @State private var isShowingGrocyScanner: Bool = false
        func handleGrocyScan(result: CodeResult) {
            self.isShowingGrocyScanner = false
            let grocyServerData = result.value.components(separatedBy: "|")
            guard grocyServerData.count == 2 else { return }

            let serverURL = grocyServerData[0]
            let apiKey = grocyServerData[1]

            if apiKey.count == 50 {
                serverProfile.grocyServerURL = ServerURL.withoutWhitespace(serverURL)
                serverProfile.grocyAPIKey = apiKey
            }
        }
        @State private var isShowingTokenScanner: Bool = false
        func handleHassTokenScan(result: CodeResult) {
            self.isShowingTokenScanner = false
            serverProfile.hassToken = result.value
        }
    #endif

    var body: some View {
        Form {
            Section("Server") {
                MyTextField(
                    textToEdit: $serverProfile.name,
                    description: "Name",
                    isCorrect: Binding.constant(true),
                    leadingIcon: MySymbols.name
                )
                MyTextField(
                    textToEdit: serverAddress,
                    description: "Server URL",
                    isCorrect: Binding.constant(true),
                    leadingIcon: MySymbols.serverURL,
                    helpText:
                        "Server-URL of your Grocy Instance (if you use Home Assistant Ingress, this can be accessed via right click on REST API Browser in the web interface)"
                )
                .textContentType(.URL)
                #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled(true)

                MyTextField(
                    textToEdit: $serverProfile.grocyAPIKey,
                    description: "Valid API key",
                    isCorrect: Binding.constant(true),
                    leadingIcon: MySymbols.apiKey,
                    helpText: "API key for the user which is shown in the Manage API keys webview. If none exist, you need to create a new one."
                )
                .autocorrectionDisabled(true)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                if !serverProfile.grocyServerURL.isEmpty, let manageKeysURL = URL(string: "\(serverProfile.grocyServerURL)/manageapikeys") {
                    Link(
                        destination: manageKeysURL,
                        label: {
                            Label("Create API key", systemImage: MySymbols.apiKey)
                        }
                    )
                }
                #if os(iOS)
                    Button(
                        action: {
                            isShowingGrocyScanner.toggle()
                        },
                        label: {
                            Label("QR-Scan", systemImage: MySymbols.qrScan)
                        }
                    )
                    .sheet(
                        isPresented: $isShowingGrocyScanner,
                        content: {
                            CodeScannerSheetView(title: "QR-Scan", symbologies: [.qr], onCodeFound: self.handleGrocyScan)
                        }
                    )
                #endif
            }
            Section("Home Assistant Ingress") {
                MyToggle(isOn: $serverProfile.useHassIngress, description: "Use Home Assistant Ingress", icon: MySymbols.homeAssistant)
                if serverProfile.useHassIngress {
                    // The field gets the whole row, so the form can place its label above it when the label is long.
                    // The QR scan is its own row, like the Grocy QR scan above.
                    MyTextField(
                        textToEdit: $serverProfile.hassToken,
                        description: "Long-lived access token",
                        isCorrect: Binding.constant(true),
                        leadingIcon: MySymbols.apiKey,
                        helpText:
                            "This token has to be generated out of your Home Assistant Web interface. To do this, open your Home Assistant Profile page, scroll down to Long-Lived Access Tokens and create one. Name it and copy the resulting Token in the App or create a QR Code and scan it (iOS)."
                    )
                    .autocorrectionDisabled(true)
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    #if os(iOS)
                        Button(
                            action: {
                                isShowingTokenScanner.toggle()
                            },
                            label: {
                                Label("Scan token QR code", systemImage: MySymbols.qrScan)
                            }
                        )
                        .sheet(
                            isPresented: $isShowingTokenScanner,
                            content: {
                                CodeScannerSheetView(title: "QR-Scan", symbologies: [.qr], onCodeFound: self.handleHassTokenScan)
                            }
                        )
                    #endif
                }
                Link(
                    destination: URL(
                        string: "https://github.com/supergeorg/Grocy-SwiftUI/blob/main/Guides/Home%20Assistant%20Ingress/HomeAssistantIngressGuide.md"
                    )!,
                    label: {
                        Label("Guide (English)", systemImage: MySymbols.guide)
                    }
                )
            }
            if let fingerprint = serverProfile.trustedCertificateFingerprint {
                Section {
                    LabeledContent("SHA-256 fingerprint") {
                        Text(fingerprint)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    Button("Don't trust this certificate", role: .destructive) {
                        serverProfile.trustedCertificateFingerprint = nil
                    }
                } header: {
                    Text("Trusted certificate")
                } footer: {
                    Text("The server's certificate isn't trusted by this device, but you trusted it for this server.")
                }
            }
            Section(
                content: {
                    ForEach(serverProfile.customHeaders ?? []) { customHeader in
                        ListElementRow(header: customHeader)
                    }
                    .onDelete(perform: deleteHeader)
                },
                header: {
                    HStack {
                        Text("Custom Headers")
                        Spacer()
                        Button(
                            action: {
                                serverProfile.customHeaders?.append(LoginCustomHeader(headerName: "", headerValue: ""))
                            },
                            label: {
                                Label("Add", systemImage: MySymbols.new)
                            }
                        )
                    }
                }
            )
        }
        .formStyle(.grouped)
        .navigationTitle("Own server")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if !isEditing {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        role: .cancel,
                        action: {
                            dismiss()
                        }
                    )
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    role: .confirm,
                    action: {
                        // An address saved by an earlier version can still contain spaces.
                        let serverURL = ServerURL.withoutWhitespace(serverProfile.grocyServerURL)
                        if serverProfile.grocyServerURL != serverURL {
                            serverProfile.grocyServerURL = serverURL
                        }
                        if isEditing {
                            if serverProfile.hasChanges {
                                serverProfile.userName = ""
                                serverProfile.displayName = ""
                                serverProfile.profilePicture = nil
                            }
                            try? serverProfile.modelContext?.save()
                        } else {
                            if selectedServerProfile == nil {
                                selectedServerProfileID = serverProfile.id
                            }
                            profileModelContext?.insert(serverProfile)
                            try? profileModelContext?.save()
                        }
                        dismiss()
                    }
                )
                .disabled(serverProfile.grocyServerURL.isEmpty || serverProfile.grocyAPIKey.isEmpty)
            }
        }
    }

    private func deleteHeader(at offsets: IndexSet) {
        serverProfile.customHeaders?.remove(atOffsets: offsets)
    }
}

#Preview("Create", traits: .previewData) {
    NavigationStack {
        ServerProfileFormView()
    }
}

#Preview("Edit", traits: .previewData) {
    NavigationStack {
        ServerProfileFormView(
            serverProfile: ServerProfile(
                name: "My Server",
                grocyServerURL: "http://homeserver.local",
                grocyAPIKey: "API_KEY",
                useHassIngress: true,
                hassToken: "HASS_TOKEN",
                customHeaders: [LoginCustomHeader(headerName: "MY_HEADER", headerValue: "Header_VAL")]
            )
        )
    }
}
