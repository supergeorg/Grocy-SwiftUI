//
//  ColorHex.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

extension Color {
    /// A color from Grocy's `#rrggbb` (or `#rgb`) notation, as the web app's color inputs store it. Nil for anything else.
    init?(grocyHex value: String) {
        var hex = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    /// The color in Grocy's `#rrggbb` notation (sRGB), or nil if it can't be converted.
    func grocyHex(in environment: EnvironmentValues = EnvironmentValues()) -> String? {
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
            let components = resolve(in: environment).cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components,
            components.count >= 3
        else { return nil }
        return "#"
            + components.prefix(3).map { component in
                let byte = UInt8((min(max(component, 0), 1) * 255).rounded())
                let hex = String(byte, radix: 16)
                return byte < 0x10 ? "0" + hex : hex
            }.joined()
    }
}
