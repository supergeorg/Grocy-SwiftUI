//
//  FormItemRow.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// An item a form lists and edits, like a quantity unit's conversion or a recipe's ingredient. On iPhone and iPad its
/// form is pushed and a swipe deletes it. The Mac's forms have no sub-pages: an "Edit…" button opens its form in a sheet
/// (`onEdit`), and the context menu edits or deletes it.
struct FormItemRow<Value: Hashable, Label: View>: View {
    var value: Value
    var onEdit: () -> Void
    var onDelete: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        #if os(macOS)
            LabeledContent {
                Button("Edit…", action: onEdit)
            } label: {
                label()
            }
            .contextMenu {
                Button("Edit…", systemImage: MySymbols.edit, action: onEdit)
                Button("Delete", systemImage: MySymbols.delete, role: .destructive, action: onDelete)
            }
        #else
            NavigationLink(value: value, label: label)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive, action: onDelete) {
                        SwiftUI.Label("Delete", systemImage: MySymbols.delete)
                    }
                }
        #endif
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        Form {
            FormItemRow(value: 1, onEdit: {}, onDelete: {}) {
                Text("1 Pack")
            }
        }
        .formStyle(.grouped)
    }
}

/// Where a form's item is edited: in a sheet on the Mac, so its form needs a Cancel button also when it edits an
/// existing item; pushed on iPhone and iPad, where the back button cancels.
enum FormItemPresentation {
    #if os(macOS)
        static let editsInSheet = true
    #else
        static let editsInSheet = false
    #endif
}
