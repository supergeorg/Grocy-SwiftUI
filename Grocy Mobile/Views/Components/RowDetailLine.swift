//
//  RowDetailLine.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import SwiftUI

/// A "Label: value" line in a list row. The value is trailing, and goes below the label
/// at accessibility text sizes, where both don't fit in one line.
struct RowDetailLine<Value: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var title: LocalizedStringKey
    @ViewBuilder var value: Value

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Text("\(Text(title)):")
                HStack(alignment: .firstTextBaseline) {
                    value
                }
            }
        } else {
            HStack {
                Text("\(Text(title)):")
                Spacer()
                value
            }
        }
    }
}
