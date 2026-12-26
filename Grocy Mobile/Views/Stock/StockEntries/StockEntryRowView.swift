//
//  StockEntryRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 22.10.23.
//

import SwiftData
import SwiftUI

/// A stock entry of a product, in the look of the stock overview's rows (`StockTableRowContent`): the amount as the
/// headline, the status, the due date, then the further facts with their symbols. The product's name is the page's title.
struct StockEntryRowView: View {
    @AppStorage("localizationKey") var localizationKey: String = "en"
    @Environment(\.grocyFeatures) private var features
    @Environment(GrocyViewModel.self) private var grocyVM

    var stockEntry: StockEntry
    var stockElement: StockElement
    var quantityUnit: MDQuantityUnit?
    /// The unit the price is shown for, and how many stock quantity units it is.
    var priceQuantityUnit: MDQuantityUnit?
    var priceFactor: Double = 1
    var location: MDLocation?
    var store: MDStore?
    var userSettings: GrocyUserSettings?
    /// The entry's userfields that are shown in tables.
    var userfields: [RowUserfieldValue] = []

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
                content
            }
        )
        .statusRowBackground(backgroundColor)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            // A flow layout, so the opened state moves to the next line instead of squeezing the amount.
            FlowLayout(spacing: Spacing.small) {
                Text("\(stockEntry.amount.formattedAmount) \(quantityUnit?.getName(amount: stockEntry.amount) ?? "")")
                    .font(.headline)
                if features.openedTracking, stockEntry.stockEntryOpen {
                    openedLabel
                }
            }
            if let status, let statusTitle {
                RowStatusLabel(title: Text(statusTitle), systemImage: status.getIconName())
            }
            if features.dueDateTracking {
                dueDate
            }
            details
            if !stockEntry.note.isEmpty {
                note
            }
            RowUserfieldsLine(values: userfields)
        }
    }

    /// Grocy sets the date when an entry is opened, but entries can be without one.
    private var openedLabel: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxSmall) {
            Image(systemName: MySymbols.open)
                .accessibilityHidden(true)
            if let openedDate = stockEntry.openedDate {
                Text("\(Text("Opened")): \(dateText(openedDate))")
            } else {
                Text("Opened")
            }
        }
        .font(.caption)
    }

    private var dueDate: some View {
        FlowLayout(spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xxSmall) {
                Image(systemName: MySymbols.date)
                    .accessibilityHidden(true)
                if stockEntry.bestBeforeDate == Date.neverOverdue {
                    Text("Never overdue")
                } else {
                    Text(dateText(stockEntry.bestBeforeDate))
                        .accessibilityLabel(Text("\(Text("Due date")): \(dateText(stockEntry.bestBeforeDate))"))
                }
            }
            if stockEntry.bestBeforeDate != Date.neverOverdue {
                Text(getRelativeDateAsText(stockEntry.bestBeforeDate, localizationKey: localizationKey) ?? "")
                    .font(.caption)
                    .italic()
            }
        }
    }

    /// The further columns of Grocy's stock entries page. Only what's set is shown.
    private var details: some View {
        RowDetailsLine {
            if features.locationTracking, let location {
                RowDetail("Location", systemImage: MySymbols.location, value: location.name)
            }
            // Like Grocy web: the store belongs to the price tracking.
            if features.stockPriceTracking, let store {
                RowDetail("Store", systemImage: MySymbols.store, value: store.name)
            }
            if features.stockPriceTracking, let price = stockEntry.price, price > 0 {
                RowDetail("Price", systemImage: MySymbols.price, value: priceText(price))
            }
            if let purchasedDate = stockEntry.purchasedDate {
                RowDetail("Purchased date", systemImage: MySymbols.purchase, value: dateWithRelativeText(purchasedDate))
            }
            // `.distantPast` stands for a timestamp that couldn't be read.
            if stockEntry.rowCreatedTimestamp != .distantPast {
                RowDetail(
                    "Timestamp",
                    systemImage: MySymbols.timestamp,
                    value: formatDateTimeAsString(stockEntry.rowCreatedTimestamp, localizationKey: localizationKey) ?? "",
                    showsTitle: true
                )
            }
        }
    }

    /// In full, over as many lines as it takes: this page is the only one that shows it.
    private var note: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxSmall) {
            Image(systemName: MySymbols.description)
            Text(stockEntry.note)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Note"))
        .accessibilityValue(Text(stockEntry.note))
    }

    private func dateText(_ date: Date) -> String {
        formatDateAsString(date, localizationKey: localizationKey) ?? ""
    }

    private func dateWithRelativeText(_ date: Date) -> String {
        guard let relativeDate = getRelativeDateAsText(date, localizationKey: localizationKey) else { return dateText(date) }
        return "\(dateText(date)) (\(relativeDate))"
    }

    /// The price per price quantity unit; Grocy keeps it per stock quantity unit.
    private func priceText(_ price: Double) -> Text {
        let formattedPrice = grocyVM.getFormattedCurrency(amount: price * priceFactor)
        guard let priceQuantityUnit else { return Text(verbatim: formattedPrice) }
        return Text("\(formattedPrice) per \(priceQuantityUnit.name)")
    }
}

#Preview(traits: .previewData) {
    let stockElement = StockElement(productID: 1, product: MDProduct(id: 1, name: "Cookies"))
    let quantityUnit = MDQuantityUnit(id: 1, name: "Pack", namePlural: "Packs")
    let dayOffsets = [2, -3, 200]
    List {
        ForEach(dayOffsets, id: \.self) { days in
            StockEntryRowView(
                stockEntry: StockEntry(
                    id: days,
                    productID: 1,
                    amount: 2,
                    bestBeforeDate: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date(),
                    purchasedDate: Calendar.current.date(byAdding: .day, value: -20, to: Date()),
                    price: 1.49,
                    stockEntryOpen: days == 2,
                    openedDate: days == 2 ? Date() : nil,
                    note: days == 2 ? "From the farmers market, opened for the birthday cake" : ""
                ),
                stockElement: stockElement,
                quantityUnit: quantityUnit,
                priceQuantityUnit: quantityUnit,
                location: MDLocation(id: 1, name: "Pantry"),
                store: MDStore(id: 1, name: "Supermarket"),
                userfields: days == 2 ? [RowUserfieldValue(id: "brand", caption: "Brand", value: "Organic")] : []
            )
        }
        StockEntryRowView(
            stockEntry: StockEntry(id: 1000, productID: 1, amount: 1, bestBeforeDate: .neverOverdue),
            stockElement: stockElement,
            quantityUnit: quantityUnit
        )
    }
}
