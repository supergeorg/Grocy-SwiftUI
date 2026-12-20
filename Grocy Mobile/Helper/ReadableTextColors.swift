//
//  ReadableTextColors.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 20.12.26.
//

import Foundation

/// Keeps text colors in HTML written by people (a recipe's preparation, equipment notes) readable.
///
/// Text pasted from a web page often keeps that page's colors, for example a light gray from a page in dark mode,
/// which can't be read on white. Colors chosen on purpose should stay. So only text whose color has too little contrast
/// to what's behind it (the page, or its own highlight) gets black or white instead, whichever can be read there.
/// The page is checked again whenever the appearance changes. Nonisolated: the print style sheet (`PrintHTML`) uses it.
nonisolated enum ReadableTextColors {
    /// The classes the script sets. Part of the document's style sheet. Children without a color of their own inherit it.
    static let css = """
        .grocy-readable-dark { color: #000 !important; }
        .grocy-readable-light { color: #fff !important; }
        """

    /// The least contrast ratio text keeps its color with (WCAG's minimum for large text).
    private static let minimumContrast = 3.0

    /// The body of a function to run on the loaded document (`callAsyncJavaScript`), in the app's own script world:
    /// it works while the content's scripts are turned off. `isDark` is whether the page is shown in dark mode.
    static func script(isDark: Bool) -> String {
        let canvas = isDark ? "[30, 30, 30]" : "[255, 255, 255]"
        return """
            const classes = ['grocy-readable-dark', 'grocy-readable-light'];
            document.querySelectorAll('.' + classes.join(', .')).forEach(element => element.classList.remove(...classes));

            const parse = value => {
                const match = /rgba?\\(([^)]+)\\)/.exec(value);
                if (!match) { return null; }
                const parts = match[1].split(/[\\s,\\/]+/).filter(part => part.length > 0).map(Number);
                return { rgb: parts.slice(0, 3), alpha: parts.length > 3 ? parts[3] : 1 };
            };
            const luminance = rgb => {
                const linear = rgb.map(channel => {
                    const value = channel / 255;
                    return value <= 0.03928 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
                });
                return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2];
            };
            const contrast = (first, second) => {
                const a = luminance(first), b = luminance(second);
                return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
            };
            const background = element => {
                for (let current = element; current; current = current.parentElement) {
                    const color = parse(getComputedStyle(current).backgroundColor);
                    if (color && color.alpha >= 0.5) { return color.rgb; }
                }
                return \(canvas);
            };

            // Parents first, so a child is checked against the color its parent got.
            const colored = document.body.querySelectorAll('[style*="color"], font[color], [bgcolor]');
            for (const element of colored) {
                const color = parse(getComputedStyle(element).color);
                if (!color) { continue; }
                const behind = background(element);
                if (contrast(color.rgb, behind) < \(minimumContrast)) {
                    element.classList.add(luminance(behind) > 0.18 ? classes[0] : classes[1]);
                }
            }
            """
    }
}
