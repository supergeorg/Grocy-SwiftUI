//
//  ServerAddressFieldTests.swift
//  Grocy Mobile
//

#if os(iOS)
    import SwiftUI
    import Testing
    import UIKit

    @testable import Grocy_Mobile

    /// Types into the server address field of the own server's form (#251).
    @MainActor
    @Suite("Server address field", .serialized)
    struct ServerAddressFieldTests {
        private func addressField(in view: UIView) -> UITextField? {
            if let field = view as? UITextField, field.keyboardType == .URL { return field }
            return view.subviews.lazy.compactMap { addressField(in: $0) }.first
        }

        /// Shows the form and types into its address field.
        private func withAddressField(_ test: (UITextField, ServerProfile) async throws -> Void) async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let profile = ServerProfile()
            window.rootViewController = UIHostingController(rootView: NavigationStack { ServerProfileFormView(serverProfile: profile) })
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
                window.windowScene = nil
            }
            try await Task.sleep(for: .milliseconds(500))
            let field = try #require(addressField(in: window))
            field.becomeFirstResponder()
            try await test(field, profile)
        }

        private func wait(until isDone: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while !isDone(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(1))
            }
        }

        /// The next text comes as soon as the field shows the last one without spaces, often in the same frame. With 1 ms, every
        /// run failed while the form removed the spaces in `onChange`; with 50 ms, a few did.
        @Test("The field uses the URL keyboard and removes spaces while typing and pasting", arguments: [1, 50])
        func removesSpaces(pause: Int) async throws {
            try await withAddressField { field, profile in
                var typedAddress = ""
                for text in ["http://", " ", "192.168.1.5 ", ":92 83"] {
                    field.insertText(text)
                    typedAddress += text.filter { $0 != " " }
                    // The form can take a while to update on a busy CI runner.
                    let deadline = ContinuousClock.now + .seconds(10)
                    while field.text != typedAddress, ContinuousClock.now < deadline {
                        try await Task.sleep(for: .milliseconds(pause))
                    }
                }
                #expect(field.text == "http://192.168.1.5:9283")
                #expect(profile.grocyServerURL == "http://192.168.1.5:9283")
                // A later update of the form doesn't bring them back.
                try await Task.sleep(for: .milliseconds(300))
                #expect(field.text == "http://192.168.1.5:9283")
            }
        }

        @Test("Removing spaces in the middle of the address keeps the cursor there")
        func keepsCursor() async throws {
            try await withAddressField { field, profile in
                field.insertText("http://grocy:9283")
                let cursor = try #require(field.position(from: field.beginningOfDocument, offset: 7))
                field.selectedTextRange = field.textRange(from: cursor, to: cursor)
                field.insertText("my ")
                try await Task.sleep(for: .milliseconds(300))
                field.insertText("home.")
                try await Task.sleep(for: .milliseconds(300))
                #expect(field.text == "http://myhome.grocy:9283")
                #expect(profile.grocyServerURL == "http://myhome.grocy:9283")
            }
        }

        /// A paste reports the new text before it moves the cursor. UIKit inserts the text some time after `paste` returned, and
        /// what is typed before that belongs in front of it, so the test types once the cursor is where it's expected.
        @Test("The cursor is after the pasted text")
        func movesCursorAfterPaste() async throws {
            try await withAddressField { field, profile in
                let pasteboard = UIPasteboard.general
                pasteboard.string = " http://192. 168.1.5 :9283 "
                defer { pasteboard.items = [] }
                field.paste(nil)
                // The form can take a while to update on a busy CI runner.
                try await wait(until: { field.text == "http://192.168.1.5:9283" && field.selectedTextRange?.start == field.endOfDocument })
                field.insertText("/grocy")
                try await wait(until: { field.text == "http://192.168.1.5:9283/grocy" })
                #expect(field.text == "http://192.168.1.5:9283/grocy")
                #expect(profile.grocyServerURL == "http://192.168.1.5:9283/grocy")
            }
        }
    }
#endif
