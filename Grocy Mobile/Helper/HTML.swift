//
//  HTML.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 09.02.26.
//

import Foundation
import SwiftUI
import WebKit

extension String {
    func htmlToAttributedString() -> AttributedString {
        guard let data = self.data(using: .utf8) else {
            return AttributedString(self)
        }

        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue,
        ]

        guard let nsAttributedString = try? unsafe NSAttributedString(data: data, options: options, documentAttributes: nil) else {
            return AttributedString(self)
        }

        return AttributedString(nsAttributedString)
    }

    /// Like `htmlToAttributedString()`, without blocking the main thread.
    func htmlToAttributedStringAsync() async -> AttributedString {
        guard let (nsAttributedString, _) = try? await NSAttributedString.fromHTML(self) else {
            return AttributedString(self)
        }
        return AttributedString(nsAttributedString)
    }
}
