//
//  FlowLayout.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 10.12.25.
//

import SwiftUI

/// Puts its items in lines, each in its ideal size, and moves the ones that don't fit to the next line. An item wider than a
/// whole line (a long text at an accessibility text size) gets the line's width, so its text wraps instead of running out of
/// the row. Texts of different sizes in a line share their baseline.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    /// The width the items use, not the whole width offered: in an `HStack` (the stock rows on the Mac) a layout that
    /// takes all of it squeezes the views beside it. Without a width (an ideal size), the items stay on one line.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? .infinity, subviews: subviews, spacing: spacing)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            let item = result.items[index]
            subview.place(
                at: CGPoint(
                    x: bounds.minX + item.origin.x,
                    y: bounds.minY + item.origin.y
                ),
                proposal: item.proposal
            )
        }
    }

    struct FlowResult {
        struct Item {
            var origin: CGPoint
            var proposal: ProposedViewSize
        }

        var items: [Item] = []
        var size: CGSize = .zero

        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var usedWidth: CGFloat = 0
            // The current line: its first item, and the most any of its items needs above and below the baseline.
            var lineStart = 0
            var ascents: [CGFloat] = []
            var lineAscent: CGFloat = 0
            var lineDescent: CGFloat = 0

            /// Moves the line's items down to the common baseline, and `y` to the line's bottom.
            func finishLine() {
                for index in items.indices[lineStart...] {
                    items[index].origin.y = y + lineAscent - ascents[index]
                }
                y += lineAscent + lineDescent
                lineStart = items.count
                lineAscent = 0
                lineDescent = 0
            }

            for subview in subviews {
                var proposal = ProposedViewSize.unspecified
                var dimensions = subview.dimensions(in: proposal)
                if dimensions.width > maxWidth {
                    proposal = ProposedViewSize(width: maxWidth, height: nil)
                    dimensions = subview.dimensions(in: proposal)
                }

                if x + dimensions.width > maxWidth && x > 0 {
                    finishLine()
                    x = 0
                    y += spacing
                }

                let ascent = dimensions[VerticalAlignment.firstTextBaseline]
                items.append(Item(origin: CGPoint(x: x, y: y), proposal: proposal))
                ascents.append(ascent)
                lineAscent = max(lineAscent, ascent)
                lineDescent = max(lineDescent, dimensions.height - ascent)
                usedWidth = max(usedWidth, x + dimensions.width)
                x += dimensions.width + spacing
            }
            finishLine()

            size = CGSize(width: usedWidth, height: y)
        }
    }
}

#Preview {
    List {
        FlowLayout {
            Text("2 Packs")
                .font(.headline)
            Text("in 2 days")
                .font(.caption)
            Text("A text that is longer than the row is wide wraps instead of running out of the row")
        }
    }
}
