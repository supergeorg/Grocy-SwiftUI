//
//  PrintHTML.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 08.12.26.
//

import Foundation

/// The building blocks of the printed documents: the page with its style sheet, escaping and embedded pictures.
nonisolated enum PrintHTML {
    /// Escapes text for HTML, keeping line breaks (like Grocy's `nl2br` for notes).
    static func text(_ string: String) -> String {
        escape(string).replacingOccurrences(of: "\n", with: "<br>")
    }

    static func escape(_ string: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(string.count)
        for character in string {
            switch character {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\"": escaped += "&quot;"
            case "'": escaped += "&#39;"
            default: escaped.append(character)
            }
        }
        return escaped
    }

    /// A string in the app's language (which can differ from the system's), escaped for HTML.
    static func localized(_ resource: LocalizedStringResource, locale: Locale) -> String {
        escape(string(resource, locale: locale))
    }

    /// A string in the app's language, not escaped.
    static func string(_ resource: LocalizedStringResource, locale: Locale) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }

    /// A picture as a `data:` URL, so the document needs nothing from the server while it's printed.
    static func imageSource(_ data: Data) -> String {
        "data:\(mimeType(of: data));base64,\(data.base64EncodedString())"
    }

    static func mimeType(of data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if bytes.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        if bytes.count >= 12, bytes.starts(with: [0x52, 0x49, 0x46, 0x46]), bytes[8...11].elementsEqual([0x57, 0x45, 0x42, 0x50]) {
            return "image/webp"
        }
        return "image/jpeg"
    }

    /// A complete document in the given language.
    static func document(title: String, locale: Locale, body: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="\(escape(locale.identifier(.bcp47)))">
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light">
        <title>\(escape(title))</title>
        <style>\(styleSheet)</style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    /// Always light and in black on white: the prints are for paper.
    private static let styleSheet = """
        :root { color-scheme: light; }
        * { box-sizing: border-box; }
        body { margin: 0; font: 11pt/1.4 -apple-system, "Helvetica Neue", Helvetica, sans-serif; color: #000; background: #fff;
            -webkit-print-color-adjust: exact; }
        h1 { font-size: 20pt; margin: 0 0 4pt; }
        h2 { font-size: 14pt; margin: 16pt 0 6pt; padding-bottom: 3pt; border-bottom: 1px solid #bbb; break-after: avoid; }
        h3 { font-size: 11pt; margin: 10pt 0 4pt; }
        h4 { font-size: 10pt; margin: 8pt 0 2pt; color: #555; }
        img { max-width: 100%; }
        .subtitle { font-size: 13pt; margin: 0 0 2pt; color: #333; }
        .meta { font-size: 9pt; color: #666; margin: 0 0 12pt; }
        .muted { color: #666; }
        .note { font-style: italic; color: #444; font-size: 10pt; }
        table { width: 100%; border-collapse: collapse; }
        th { text-align: left; font-size: 9pt; text-transform: uppercase; letter-spacing: 0.03em; color: #555;
            border-bottom: 1px solid #999; padding: 3pt 6pt; }
        td { vertical-align: top; padding: 4pt 6pt; border-bottom: 1px solid #e3e3e3; }
        tbody tr:nth-child(even) td { background: #f6f6f6; }
        tr { break-inside: avoid; }
        tbody tr.group td { background: #fff; font-weight: 600; padding-top: 10pt; border-bottom: 1px solid #999; }
        td.amount { white-space: nowrap; width: 1%; text-align: right; }
        .done { text-decoration: line-through; color: #777; }
        ul.checklist { list-style: none; margin: 0; padding: 0; }
        ul.checklist li { display: flex; gap: 8pt; padding: 4pt 0; border-bottom: 1px solid #e3e3e3; break-inside: avoid; }
        ul.checklist li::before { content: ""; flex: none; width: 10pt; height: 10pt; margin-top: 2pt; border: 1px solid #555;
            border-radius: 2pt; }
        ul.checklist li.done::before { background: #777; }
        .list-heading { font-weight: 600; margin: 10pt 0 2pt; }
        .notes { margin-top: 16pt; }
        .recipe + .recipe { break-before: page; }
        .recipe-picture { width: 100%; height: 6.5cm; object-fit: cover; border-radius: 6pt; margin-bottom: 10pt; }
        .facts { display: flex; flex-wrap: wrap; gap: 4pt 24pt; margin: 6pt 0 4pt; }
        .fact .label { font-size: 9pt; color: #555; }
        .fact .value { font-size: 14pt; font-weight: 600; }
        ul.ingredients { list-style: none; margin: 0; padding: 0; }
        ul.ingredients li { padding: 3pt 0; border-bottom: 1px solid #eee; break-inside: avoid; }
        ul.ingredients .amount { font-weight: 600; }
        .preparation { line-height: 1.5; }
        /* Text pasted from a web page can keep that page's text color, for example a light gray from a page in dark mode. */
        .preparation * { color: inherit !important; }
        .preparation img { height: auto; }
        """
}
