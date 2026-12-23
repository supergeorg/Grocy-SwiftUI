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

        @Test("The field uses the URL keyboard and removes spaces while typing and pasting")
        func removesSpaces() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: NavigationStack { ServerProfileFormView() })
            window.makeKeyAndVisible()
            defer {
                window.isHidden = true
                window.rootViewController = nil
                window.windowScene = nil
            }
            try await Task.sleep(for: .milliseconds(500))

            let field = try #require(addressField(in: window))
            field.becomeFirstResponder()
            var typedAddress = ""
            for text in ["http://", " ", "192.168.1.5 ", ":92 83"] {
                field.insertText(text)
                typedAddress += text.filter { $0 != " " }
                // The form removes the spaces in its next update, which can take a while on a busy CI runner.
                let deadline = ContinuousClock.now + .seconds(10)
                while field.text != typedAddress, ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
            #expect(field.text == "http://192.168.1.5:9283")
        }
    }
#endif
