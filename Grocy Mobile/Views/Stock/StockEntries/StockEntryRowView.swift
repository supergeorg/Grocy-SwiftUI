//
//  StockEntryRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 22.10.23.
//

import SwiftData
import SwiftUI

struct StockEntryRowView: View {
    @AppStorage("localizationKey") var localizationKey: String = "en"
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.grocyFeatures) private var features

    var stockEntry: StockEntry
    var stockElement: StockElement
    var product: MDProduct?
    var quantityUnit: MDQuantityUnit?
    var location: MDLocation?
    var store: MDStore?
    var currency: String?
    var userSettings: GrocyUserSettings?

    /// The entry's due status, shown by the row background and, so it isn't told by color alone, as a label.
    private var status: ProductStatus? {
        guard features.dueDateTracking else { return nil }
        // By day, like the stock overview: due today counts as due soon, and the last day of "due soon" is included.
        switch DueUrgency.forDay(of: stockEntry.bestBeforeDate, dueSoonDays: userSettings?.stockDueSoonDays ?? 5) {
        case .overdue, .expired:
            return stockElement.dueType == .expires ? .expired : .overdue
        case .dueToday, .dueSoon:
            return .expiringSoon
        case nil:
            return nil
        }
    }

    var backgroundColor: Color? {
        switch status {
        case .expiringSoon: Color(.GrocyColors.grocyYellowBackground)
        case .overdue: Color(.GrocyColors.grocyGrayBackground)
        case .expired: Color(.GrocyColors.grocyRedBackground)
        default: nil
        }
    }

    private var statusTitle: LocalizedStringKey? {
        switch status {
        case .expiringSoon: "Due soon"
        case .overdue: "Overdue"
        case .expired: "Expired"
        default: nil
        }
    }

    var body: some View {
        // Destination-based: the stock entries are pushed from many stacks (and shown at the root of sheets), and a
        // destination registered on a pushed page isn't found.
        NavigationLink(
            destination: {
                StockEntryFormView(existingStockEntry: stockEntry)
            },
            label: {
                VStack(alignment: .leading) {
                    Text("\(Text("Product")): \(product?.name ?? "")")
                        .font(.headline)
                    if let status, let statusTitle {
                        RowStatusLabel(title: Text(statusTitle), systemImage: status.getIconName())
                    }

                    Text(
                        "\(Text("Amount")): \(stockEntry.amount.formattedAmount) \(quantityUnit?.getName(amount: stockEntry.amount) ?? "") \(Text(features.openedTracking && stockEntry.stockEntryOpen == true ? "Opened" : ""))"
                    )

                    if !features.dueDateTracking {
                        EmptyView()
                    } else if stockEntry.bestBeforeDate == Date.neverOverdue {
                        HStack(alignment: .bottom) {
                            Text("\(Text("Due date")): ")
                            Text("Never overdue")
                                .italic()
                        }
                    } else {
                        HStack(alignment: .bottom) {
                            Text("\(Text("Due date")): \(formatDateAsString(stockEntry.bestBeforeDate, localizationKey: localizationKey) ?? "")")
                            Text(getRelativeDateAsText(stockEntry.bestBeforeDate, localizationKey: localizationKey) ?? "")
                                .font(.caption).italic()
                        }
                    }

                    if features.locationTracking, let location {
                        Text("\(Text("Location")): \(location.name)")
                    }

                    if let store {
                        Text("\(Text("Store")): \(store.name)")
                    }

                    if let price = stockEntry.price, price > 0 {
                        Text("\(Text("Price")): \(price.formattedAmount) \(currency ?? "")")
                    }

                    HStack(alignment: .bottom) {
                        Text("\(Text("Purchased date")): \(formatDateAsString(stockEntry.purchasedDate, localizationKey: localizationKey) ?? "")")
                        Text(getRelativeDateAsText(stockEntry.purchasedDate, localizationKey: localizationKey) ?? "")
                            .font(.caption).italic()
                    }

                    if !stockEntry.note.isEmpty {
                        Text("\(Text("Note")): \(stockEntry.note)")
                    }
                }
            }
        )
        .statusRowBackground(backgroundColor)
    }
}

#Preview(traits: .previewData) {
    let product = MDProduct(id: 1, name: "Cookies")
    List {
        StockEntryRowView(
            stockEntry: StockEntry(
                id: 1,
                productID: 1,
                amount: 2,
                bestBeforeDate: Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date(),
                price: 1.49
            ),
            stockElement: StockElement(productID: 1, product: product),
            product: product
        )
    }
}
