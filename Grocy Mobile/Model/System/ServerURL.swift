//
//  ServerURL.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 23.12.26.
//

import Foundation

/// Checks the server address a person typed, pasted or scanned (#251).
nonisolated enum ServerURL {
    /// The address without the spaces and line breaks that pasting or the keyboard's suggestions add around it.
    static func trimmed(_ address: String) -> String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The address without any spaces and line breaks, for the field it's entered in: a URL never contains them.
    static func withoutWhitespace(_ address: String) -> String {
        address.filter { !$0.isWhitespace }
    }

    /// The UTF-16 length of the text after the part that an edit inserted or replaced, which is where the cursor belongs.
    static func lengthAfterEdit(from oldText: String, to newText: String) -> Int {
        let old = Array(oldText.utf16)
        let new = Array(newText.utf16)
        let unchangedStart = zip(old, new).prefix { $0 == $1 }.count
        return zip(old.dropFirst(unchangedStart).reversed(), new.dropFirst(unchangedStart).reversed()).prefix { $0 == $1 }.count
    }

    /// The URL of a web address, or nil if it can't be requested: `URL(string:)` fails for `192.168.1.5:9283`, and accepts
    /// `grocy.local:9283` with `grocy.local` as its scheme.
    static func webURL(from address: String) -> URL? {
        guard let url = URL(string: address),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }
}
