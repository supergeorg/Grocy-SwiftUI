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
    /// The HTML as an attributed string, converted without blocking the main thread.
    func htmlToAttributedStringAsync() async -> AttributedString {
        guard let (nsAttributedString, _) = try? await NSAttributedString.fromHTML(self) else {
            return AttributedString(self)
        }
        return AttributedString(nsAttributedString)
    }
}
