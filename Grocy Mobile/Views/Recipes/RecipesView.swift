//
//  RecipesView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 02.12.22.
//

import SwiftData
import SwiftUI

enum RecipeInteraction: Hashable, Identifiable {
    case showRecipe(recipe: Recipe)
    case editRecipe(recipe: Recipe)

    var id: Self { self }
}

enum RecipeSortOption: Hashable, RawRepresentable {
    case name
    case dueScore

    var rawValue: String {
        switch self {
        case .name:
            return "name"
        case .dueScore:
            return "dueScore"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "name":
            self = .name
        case "dueScore":
            self = .dueScore
        default:
            return nil
        }
    }
}

/// How the recipe overview shows the recipes.
enum RecipesLayout: String {
    /// Rows with a small picture.
    case list
    /// Cards with a large picture, in at least two columns.
    case gallery
    /// A table with Grocy web's columns (experimental, only on the Mac).
    case table

    /// The list in compact width, where the screen is narrow; the gallery in regular width and on Mac, where there's room for pictures.
    /// From the size class rather than the device, so the inner display of iPhone Duo gets the gallery.
    static func defaultLayout(for horizontalSizeClass: UserInterfaceSizeClass?) -> RecipesLayout {
        horizontalSizeClass == .compact ? .list : .gallery
    }
}

struct RecipesView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @Query(sort: \Recipe.name, order: .forward) var recipes: Recipes
    @Query var recipeFulfilments: RecipeFulfilments

    @State private var initialLoadDone = false
    /// The recipes' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.recipes)
    @State private var searchString: String = ""
    @State private var showAddRecipe: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var showImportRecipe: Bool = false
    @State private var recipeActionsRouter = RecipeActionsRouter()
    @AppStorage("RecipesView.sortOption") private var sortOption: RecipeSortOption = .dueScore
    @AppStorage("RecipesView.sortOrder") private var sortOrderKey: String = "reverse"
    @State private var filteredStatus: RecipeStatus = .all
    /// Only set once the user picks a layout; until then it follows the width (`RecipesLayout.defaultLayout(for:)`).
    @AppStorage("RecipesView.layout") private var storedLayout: RecipesLayout?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var layout: RecipesLayout {
        #if os(iOS)
            // The table is only offered on the Mac.
            if storedLayout == .table { return RecipesLayout.defaultLayout(for: horizontalSizeClass) }
        #endif
        return storedLayout ?? RecipesLayout.defaultLayout(for: horizontalSizeClass)
    }
    #if os(macOS)
        /// The recipe the table opens.
        @State private var openedRecipe: Recipe?
    #endif
    /// Width of the gallery, to fit as many columns as possible.
    @State private var galleryWidth: CGFloat = 0

    private var sortOrder: SortOrder {
        sortOrderKey == "forward" ? .forward : .reverse
    }

    private var setSortOrder: ((SortOrder) -> Void) {
        { newValue in
            sortOrderKey = newValue == .forward ? "forward" : "reverse"
        }
    }

    private let dataToUpdate: [ObjectEntities] = [.recipes, .products]
    private let additionalDataToUpdate: [AdditionalEntities] = [.recipeFulfillments]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    private var fulfilmentsByRecipeID: [Int: RecipeFulfilment] {
        Dictionary(recipeFulfilments.map { ($0.recipeID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func getFilteredRecipes(for status: RecipeStatus, fulfilments: [Int: RecipeFulfilment]) -> Recipes {
        recipes
            .filter({ $0.type == .normal })
            .filter({ searchString.isEmpty ? true : $0.name.localizedCaseInsensitiveContains(searchString) })
            .filter({ recipe in
                let fulfillment = fulfilments[recipe.id]

                switch status {
                case .all:
                    return true
                case .enoughInStock:
                    return fulfillment?.needFulfilled == true
                case .alreadyOnShoppingList:
                    return fulfillment?.needFulfilledWithShoppingList == true && fulfillment?.needFulfilled != true
                case .notEnoughInStock:
                    return fulfillment?.needFulfilled != true && fulfillment?.needFulfilledWithShoppingList != true
                }
            })
    }

    var filteredRecipes: Recipes {
        filteredRecipes(fulfilments: fulfilmentsByRecipeID)
    }

    private func filteredRecipes(fulfilments: [Int: RecipeFulfilment]) -> Recipes {
        let filtered = getFilteredRecipes(for: filteredStatus, fulfilments: fulfilments)

        switch sortOption {
        case .name:
            return filtered.sorted { recipe1, recipe2 in
                let comparison = recipe1.name.localizedCaseInsensitiveCompare(recipe2.name)
                let result = comparison == .orderedAscending
                return sortOrder == .forward ? result : !result
            }
        case .dueScore:
            return filtered.sorted { recipe1, recipe2 in
                let fulfillment1 = fulfilments[recipe1.id]?.dueScore ?? 0
                let fulfillment2 = fulfilments[recipe2.id]?.dueScore ?? 0
                let result = fulfillment1 < fulfillment2
                return sortOrder == .forward ? result : !result
            }
        }
    }

    /// The number of recipes for each status, with one lookup table for all of them.
    private var recipeCounts: [RecipeStatus: Int] {
        let fulfilments = fulfilmentsByRecipeID
        return Dictionary(
            uniqueKeysWithValues: [RecipeStatus.enoughInStock, .alreadyOnShoppingList, .notEnoughInStock].map { status in
                (status, getFilteredRecipes(for: status, fulfilments: fulfilments).count)
            }
        )
    }

    /// As many columns as fit, but at least two.
    private var galleryColumns: [GridItem] {
        let usableWidth = galleryWidth - 2 * Spacing.large + Spacing.medium
        let count = max(2, Int(usableWidth / (Sizes.recipeCardMinWidth + Spacing.medium)))
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.medium, alignment: .top), count: count)
    }

    #if os(macOS)
        /// The recipes as a table (experimental), with the same filters and search as the list.
        private var recipesTable: some View {
            let fulfilments = fulfilmentsByRecipeID
            return RecipesTableView(
                items: filteredRecipes(fulfilments: fulfilments).map { RecipesTableItem(recipe: $0, fulfillment: fulfilments[$0.id]) },
                sortOption: $sortOption,
                sortOrder: sortOrder,
                setSortOrder: setSortOrder,
                recipe: { id in recipes.first(where: { $0.id == id }) },
                onOpen: { recipe in openedRecipe = recipe }
            )
            .navigationDestination(item: $openedRecipe) { recipe in
                RecipeView(initialRecipe: recipe)
            }
        }
    #endif

    @ViewBuilder
    private var recipesContent: some View {
        let fulfilments = fulfilmentsByRecipeID
        let filteredRecipes = filteredRecipes(fulfilments: fulfilments)
        switch layout {
        case .table:
            #if os(macOS)
                recipesTable
            #else
                // The table is only offered on the Mac.
                EmptyView()
            #endif
        case .list:
            let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
            List {
                ForEach(filteredRecipes, id: \.id) { recipe in
                    NavigationLink(value: RecipeInteraction.showRecipe(recipe: recipe)) {
                        RecipeRowView(
                            recipe: recipe,
                            fulfillment: fulfilments[recipe.id],
                            userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: recipe.id)
                        )
                    }
                    .recipeRowActions(recipe)
                }
            }
            .tableUserfieldValues($rowUserfields, objectIDs: filteredRecipes.map(\.id))
        case .gallery:
            ScrollView {
                LazyVGrid(columns: galleryColumns, spacing: Spacing.medium) {
                    ForEach(filteredRecipes, id: \.id) { recipe in
                        NavigationLink(value: RecipeInteraction.showRecipe(recipe: recipe)) {
                            RecipeCardView(recipe: recipe, fulfillment: fulfilments[recipe.id])
                        }
                        .buttonStyle(.plain)
                        .contextMenu { RecipeMenuEntriesView(recipe: recipe) }
                    }
                }
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.small)
            }
            #if os(iOS)
                // A scroll view has the plain background; the lists of the other overviews have the grouped one, so the gallery uses the same system color
                .background(Color(.systemGroupedBackground))
            #endif
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                galleryWidth = width
            }
        }
    }

    var body: some View {
        recipesContent
            .overlay {
                if !grocyVM.failedToLoadObjects.isDisjoint(with: dataToUpdate)
                    || !grocyVM.failedToLoadAdditionalObjects.isDisjoint(with: additionalDataToUpdate)
                {
                    // A failed load isn't "no recipes".
                    ServerProblemView()
                } else if !recipes.contains(where: { $0.type == .normal }) {
                    EmptyDataView(objects: [.recipes]) {
                        ContentUnavailableView {
                            Label("No recipe defined. Please create one.", systemImage: MySymbols.recipe)
                        } actions: {
                            Button("Create recipe") {
                                showAddRecipe = true
                            }
                        }
                    }
                } else if filteredRecipes.isEmpty {
                    if filteredStatus != .all {
                        // Say that the filter hides recipes, so a recipe that exists isn't taken for missing.
                        ContentUnavailableView {
                            Label("No recipes", systemImage: MySymbols.filter)
                        } description: {
                            Text("No recipe matches the filter.")
                        } actions: {
                            Button("Clear filter") {
                                filteredStatus = .all
                            }
                        }
                    } else {
                        ContentUnavailableView.search
                    }
                }
            }
            .refreshable(action: {
                await grocyVM.refresh { await updateData() }
            })
            // The capsules float in a bar above the recipes (the navigation layer), as in the other overviews
            .floatingTopBar {
                let counts = recipeCounts
                RecipeFilterActionsView(
                    filteredStatus: $filteredStatus,
                    enoughInStockCount: counts[.enoughInStock] ?? 0,
                    alreadyOnShoppingListCount: counts[.alreadyOnShoppingList] ?? 0,
                    notEnoughInStockCount: counts[.notEnoughInStock] ?? 0
                )
                .padding(.vertical, Spacing.small)
            }
            .navigationTitle("Recipes")
            .actionFailureAlert()
            .recipeActions(router: recipeActionsRouter)
            .sheet(isPresented: $showAddRecipe) {
                NavigationStack {
                    RecipeFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
            .sheet(isPresented: $showImportRecipe) {
                NavigationStack {
                    RecipeImportView()
                }
                .presentationSizing(.form)
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.importRecipe, in: addTransition))
                #endif
            }
            .task {
                await updateData()
                initialLoadDone = true
            }
            .onAppear {
                guard !initialLoadDone else { return }
                Task { await updateData() }
            }
            .searchable(text: $searchString)
            .animation(.default, value: filteredStatus)
            .animation(.default, value: sortOption)
            .animation(.default, value: sortOrderKey)
            .animation(.default, value: searchString)
            .toolbar {
                ToolbarItemGroup(placement: .listOptions) {
                    sortMenu
                    layoutPicker
                }
                #if os(macOS)
                    MacReloadToolbarItems(isShown: layout == .table) { await updateData() }
                #endif
                ToolbarItem(
                    placement: .primaryAction,
                    content: {
                        Button(
                            action: {
                                showImportRecipe = true
                            },
                            label: {
                                Label("Import recipe from website", systemImage: MySymbols.importRecipe)
                                    .macHelp("Import recipe from website")
                            }
                        )
                    }
                )
                #if os(iOS)
                    .matchedTransitionSource(id: ZoomTransitionID.importRecipe, in: addTransition)
                #endif
                ToolbarItem(
                    placement: .primaryAction,
                    content: {
                        Button(
                            action: {
                                showAddRecipe = true
                            },
                            label: {
                                Label("Create recipe", systemImage: MySymbols.new)
                                    .macHelp("Create recipe")
                            }
                        )
                    }
                )
                #if os(iOS)
                    .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
                #endif
            }
    }

    /// Shows the current layout's symbol; choosing switches between the list and the gallery.
    var layoutPicker: some View {
        Picker("Layout", selection: Binding(get: { layout }, set: { storedLayout = $0 }).animation()) {
            Label("List", systemImage: MySymbols.layoutList)
                .tag(RecipesLayout.list)
            Label("Gallery", systemImage: MySymbols.layoutGallery)
                .tag(RecipesLayout.gallery)
            #if os(macOS)
                Label("Table (experimental)", systemImage: MySymbols.tableColumn)
                    .tag(RecipesLayout.table)
            #endif
        }
        #if os(macOS)
            // A menu picker in the macOS toolbar shows an empty title; a segmented control with symbols is the Mac's usual view switcher (like Finder).
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .macHelp("Layout")
        #else
            .pickerStyle(.menu)
        #endif
    }

    var sortMenu: some View {
        Menu(
            content: {
                Picker(
                    "Sort category",
                    systemImage: MySymbols.sortCategory,
                    selection: $sortOption,
                    content: {
                        Label("Name", systemImage: MySymbols.name)
                            .labelStyle(.titleAndIcon)
                            .tag(RecipeSortOption.name)
                        Label("Due score", systemImage: MySymbols.due)
                            .labelStyle(.titleAndIcon)
                            .tag(RecipeSortOption.dueScore)
                    }
                )
                #if os(iOS)
                    .pickerStyle(.menu)
                #else
                    .pickerStyle(.inline)
                #endif

                Picker(
                    "Sort order",
                    systemImage: MySymbols.sortOrder,
                    selection: Binding(
                        get: { sortOrder },
                        set: { setSortOrder($0) }
                    ),
                    content: {
                        Label("Ascending", systemImage: MySymbols.sortForward)
                            .labelStyle(.titleAndIcon)
                            .tag(SortOrder.forward)
                        Label("Descending", systemImage: MySymbols.sortReverse)
                            .labelStyle(.titleAndIcon)
                            .tag(SortOrder.reverse)
                    }
                )
                #if os(iOS)
                    .pickerStyle(.menu)
                #else
                    .pickerStyle(.inline)
                #endif
            },
            label: {
                Label("Sort", systemImage: MySymbols.sort)
                    .macHelp("Sort")
            }
        )
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        RecipesView()
    }
}
