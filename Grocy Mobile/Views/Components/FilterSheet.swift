//
//  FilterSheet.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 06.12.26.
//

import SwiftUI

extension View {
    /// The filter sheet of an overview or journal: the filter's pickers with a Done button and a "Clear filter" button that
    /// resets the filter (`onClear`) and closes the sheet.
    func filterSheet<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content,
        onClear: @escaping () -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            NavigationStack {
                content()
                    .navigationTitle("Filter")
                    #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(role: .confirm) {
                                isPresented.wrappedValue = false
                            }
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Clear filter", role: .destructive) {
                                onClear()
                                isPresented.wrappedValue = false
                            }
                        }
                    }
            }
            .presentationDetents([.medium])
            // The filter is a list of pickers.
            .filterSheetSize()
        }
    }
}
