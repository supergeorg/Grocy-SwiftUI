//
//  RecipesTableView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftUI

/// One recipe of the recipes table, with the values its columns show and sort by (values, not the model, which a sync
/// can delete while the table still shows it).
nonisolated struct RecipesTableItem: UserfieldTableRow {
    var id: Int
    var userfieldValues: [MasterDataTableValue] = []

    func userfieldObjectID(for entity: String) -> Int? {
        entity == "recipes" ? id : nil
    }

    var name: String
    var desiredServings: Double
    var dueScore: Int
    var calories: Double
    var costsPerServing: Double
    /// Orders the requirements column: enough in stock first, then on the shopping list, then missing ingredients.
    var fulfillmentRank: Int
    var needFulfilled: Bool?
    var needFulfilledWithShoppingList: Bool
    var missingProductsCount: Int

    @MainActor
    init(recipe: Recipe, fulfillment: RecipeFulfilment?) {
        id = recipe.id
        name = recipe.name
        desiredServings = recipe.desiredServings
        dueScore = fulfillment?.dueScore ?? 0
        calories = fulfillment?.calories ?? 0
        costsPerServing = fulfillment?.costsPerServing ?? 0
        needFulfilled = fulfillment?.needFulfilled
        needFulfilledWithShoppingList = fulfillment?.needFulfilledWithShoppingList ?? false
        missingProductsCount = fulfillment?.missingProductsCount ?? 0
        fulfillmentRank =
            if fulfillment?.needFulfilled == true {
                0
            } else if fulfillment?.needFulfilledWithShoppingList == true {
                1
            } else {
                2
            }
    }
}

#if os(macOS)
    /// The recipes overview as a table on the Mac (experimental), with the filters and search of the list. The visible
    /// columns and the sorted column are shared with the table of Grocy web's recipes page (`views/recipes.blade.php`);
    /// energy and costs, the order and the widths stay on this Mac.
    struct RecipesTableView: View {
        var items: [RecipesTableItem]
        /// The recipes overview's sort setting, which the sortable columns share with the sort menu.
        @Binding var sortOption: RecipeSortOption
        var sortOrder: SortOrder
        var setSortOrder: (SortOrder) -> Void
        /// The recipe of a row, for its context menu and to open it.
        var recipe: (_ id: Int) -> Recipe?
        var onOpen: (_ recipe: Recipe) -> Void

        @Environment(GrocyViewModel.self) private var grocyVM
        @Environment(\.grocyFeatures) private var features
        @State private var userfields = TableUserfieldColumns(.recipes)
        @State private var selection: Set<RecipesTableItem.ID> = []
        @State private var tableSortOrder: [KeyPathComparator<RecipesTableItem>] = []
        @SceneStorage("RecipesTableView.columns") private var columnCustomization: TableColumnCustomization<RecipesTableItem>

        /// The items with the values of their userfield columns.
        private var rows: [RecipesTableItem] {
            let userfields = self.userfields
            guard !userfields.fields(grocyVM: grocyVM).isEmpty else { return items }
            return items.map { userfields.filled($0, grocyVM: grocyVM) }
        }

        var body: some View {
            Table(rows.sorted(using: tableSortOrder), selection: $selection, sortOrder: $tableSortOrder, columnCustomization: $columnCustomization) {
                TableColumn("Name", value: \.name) { item in
                    Text(item.name)
                        .fontWeight(.semibold)
                }
                .width(min: Sizes.macOSTableNameColumnMinWidth, ideal: Sizes.macOSTableNameColumnIdealWidth)
                .customizationID("name")
                .disabledCustomizationBehavior(.visibility)

                TableColumn("Desired servings", value: \.desiredServings) { item in
                    Text(item.desiredServings.formattedAmount)
                }
                .alignment(.numeric)
                .customizationID("desiredServings")
                .defaultVisibility(.hidden)

                TableColumn("Due score", value: \.dueScore) { item in
                    Text("\(item.dueScore)")
                }
                .alignment(.numeric)
                .customizationID("dueScore")

                TableColumn("Requirements fulfilled", value: \.fulfillmentRank) { item in
                    requirementsLabel(item)
                }
                .customizationID("requirements")

                TableColumn("Energy", value: \.calories) { item in
                    if item.calories > 0 {
                        Text("\(item.calories.formattedAmount) kcal")
                    }
                }
                .alignment(.numeric)
                .customizationID("calories")
                .defaultVisibility(.hidden)

                TableColumn("Costs per serving", value: \.costsPerServing) { item in
                    if features.stockPriceTracking, item.costsPerServing >= 0.01 {
                        Text(grocyVM.getFormattedCurrency(amount: item.costsPerServing))
                    }
                }
                .alignment(.numeric)
                .customizationID("costsPerServing")
                .defaultVisibility(.hidden)

                userfieldTableColumns(userfields.columns(grocyVM: grocyVM), grocyVM: grocyVM)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds()
            .contextMenu(forSelectionType: RecipesTableItem.ID.self) { ids in
                if ids.count == 1, let id = ids.first, let recipe = recipe(id) {
                    RecipeMenuEntriesView(recipe: recipe)
                }
            } primaryAction: { ids in
                // A double click or Return shows the recipe, like a click on a row of the list.
                if ids.count == 1, let id = ids.first, let recipe = recipe(id) {
                    onOpen(recipe)
                }
            }
            .onAppear {
                tableSortOrder = comparators(option: sortOption, order: sortOrder)
            }
            .tableUserfieldValues($userfields, objectIDs: items.map(\.id))
            .grocyWebTableLayout(
                .recipes,
                columns: [
                    GrocyWebTableColumn(2, "desiredServings", sortedBy: \.desiredServings),
                    GrocyWebTableColumn(3, "dueScore", sortedBy: \.dueScore),
                    GrocyWebTableColumn(4, "requirements", sortedBy: \.fulfillmentRank),
                ] + userfields.webColumns(grocyVM: grocyVM),
                sortOnlyColumns: [GrocyWebTableColumn(1, "name", sortedBy: \.name)],
                customization: $columnCustomization,
                sortOrder: $tableSortOrder
            )
            .onChange(of: tableSortOrder) { _, newValue in
                // A column the sort menu also knows sets the overview's sort, so the list sorts the same way.
                guard let first = newValue.first else { return }
                let option: RecipeSortOption? =
                    switch first.keyPath {
                    case \RecipesTableItem.name: .name
                    case \RecipesTableItem.dueScore: .dueScore
                    default: nil
                    }
                if let option {
                    sortOption = option
                    setSortOrder(first.order)
                }
            }
            .onChange(of: sortOption) { _, newValue in
                if tableSortOrder != comparators(option: newValue, order: sortOrder) {
                    tableSortOrder = comparators(option: newValue, order: sortOrder)
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                if tableSortOrder != comparators(option: sortOption, order: newValue) {
                    tableSortOrder = comparators(option: sortOption, order: newValue)
                }
            }
        }

        /// Like Grocy web's column: a symbol and the state in words.
        @ViewBuilder
        private func requirementsLabel(_ item: RecipesTableItem) -> some View {
            if let needFulfilled = item.needFulfilled {
                if needFulfilled {
                    TableStatusCapsule(
                        title: Text("Enough in stock"),
                        systemImage: MySymbols.fulfilled,
                        color: Color(.GrocyColors.grocyGreen),
                        background: .clear
                    )
                } else if item.needFulfilledWithShoppingList {
                    TableStatusCapsule(
                        title: Text("Not enough in stock, but already on the shopping list"),
                        systemImage: MySymbols.partiallyFulfilled,
                        color: Color(.GrocyColors.grocyYellow),
                        background: .clear
                    )
                } else {
                    TableStatusCapsule(
                        title: Text("Not enough in stock, \(item.missingProductsCount) ingredient missing"),
                        systemImage: MySymbols.notFulfilled,
                        color: Color(.GrocyColors.grocyRed),
                        background: .clear
                    )
                }
            }
        }

        private func comparators(option: RecipeSortOption, order: SortOrder) -> [KeyPathComparator<RecipesTableItem>] {
            switch option {
            case .name: [KeyPathComparator(\RecipesTableItem.name, order: order)]
            case .dueScore: [KeyPathComparator(\RecipesTableItem.dueScore, order: order)]
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var sortOption = RecipeSortOption.name
        NavigationStack {
            RecipesTableView(
                items: [],
                sortOption: $sortOption,
                sortOrder: .forward,
                setSortOrder: { _ in },
                recipe: { _ in nil },
                onOpen: { _ in }
            )
        }
    }
#endif
