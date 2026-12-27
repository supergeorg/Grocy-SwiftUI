//
//  StockEntriesFilterView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 27.12.26.
//

import SwiftData
import SwiftUI

/// The filter of a product's stock entries, like Grocy web's: by location.
struct StockEntriesFilterView: View {
    @Query(filter: #Predicate<MDLocation> { $0.active }, sort: \MDLocation.name, order: .forward) var mdLocations: MDLocations

    @Binding var filteredLocationID: Int?

    var body: some View {
        List {
            Picker(
                selection: $filteredLocationID,
                content: {
                    Text("All").tag(nil as Int?)
                    ForEach(mdLocations, id: \.id) { location in
                        Text(location.name).tag(location.id as Int?)
                    }
                },
                label: {
                    Label("Location", systemImage: MySymbols.location)
                        .foregroundStyle(.primary)
                }
            )
        }
    }
}

#Preview(traits: .previewData) {
    @Previewable @State var filteredLocationID: Int? = nil

    NavigationStack {
        StockEntriesFilterView(filteredLocationID: $filteredLocationID)
    }
}
