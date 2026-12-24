//
//  RecipeView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 23.11.23.
//

import SwiftData
import SwiftUI

// MARK: - Main View

struct RecipeView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query var mdProducts: MDProducts
    @Query var recipes: Recipes
    @Query private var ingredientsAll: [RecipePosResolvedElement]
    @Query private var fulfilments: RecipeFulfilments
    @Query private var nestings: RecipesNesting
    @Query private var userSettingsList: GrocyUserSettingsList

    var initialRecipe: Recipe
    @State private var recipe: Recipe

    @State private var errorMessage: String? = nil
    @State private var isProcessing: Bool = false
    @State private var showConsumeAllNeeded: Bool = false
    @State private var showAddToShLSelection: Bool = false
    @State private var showCooking: Bool = false
    @State private var showEditRecipe: Bool = false
    @State private var isPrinting: Bool = false
    /// While the print is prepared (pictures loaded, pages laid out), before the print panel appears.
    @State private var isPreparingPrint: Bool = false
    /// The visible height of the list, which limits the picture's height.
    @State private var visibleHeight: CGFloat = 0
    #if os(macOS)
        @Environment(\.openWindow) private var openWindow
    #endif
    /// The ingredients ticked off, shared with the cooking mode's mise en place (also in its own window on the Mac).
    @State private var miseEnPlace = MiseEnPlaceStore.shared
    private var readyIngredients: Set<String> {
        get { miseEnPlace[recipe.id] }
        nonmutating set { miseEnPlace[recipe.id] = newValue }
    }

    @State private var addToShLItems: [AddMissingToShLItem] = []

    /// The icon column of `RowIconLabelStyle`, to start a note under a row's title.
    @ScaledMetric(relativeTo: .body) private var rowIconWidth: CGFloat = Sizes.rowIconWidth

    private let dataToUpdate: [ObjectEntities] = [.quantity_units, .quantity_unit_conversions, .recipes, .recipes_pos_resolved, .recipes_nestings, .products]
    private let additionalDataToUpdate: [AdditionalEntities] = [.recipeFulfillments, .user_settings]

    init(initialRecipe: Recipe) {
        self.initialRecipe = initialRecipe
        self.recipe = initialRecipe
        let recipeID = initialRecipe.id
        // Queries instead of fetches in computed properties, so the ingredients appear as soon as the sync stored them.
        _ingredientsAll = Query(filter: #Predicate<RecipePosResolvedElement> { $0.recipeID == recipeID }, sort: \.productName)
        _fulfilments = Query(filter: #Predicate<RecipeFulfilment> { $0.recipeID == recipeID })
        _nestings = Query(filter: #Predicate<RecipeNesting> { $0.recipeID == recipeID }, sort: \.id)
    }

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate, additionalObjects: additionalDataToUpdate)
    }

    // MARK: Computed

    private var fulfilment: RecipeFulfilment? { fulfilments.first }

    private var userSettings: GrocyUserSettings? { userSettingsList.first }

    /// Ingredient groups in display order: ungrouped ingredients first, then the groups by name,
    /// each split by product group when the Grocy user setting asks for it.
    private var groupedIngredients: [RecipeIngredientGroup] {
        ingredientsAll.groupedForDisplay(byProductGroup: userSettings?.recipeIngredientsGroupByProductGroup ?? false)
    }

    /// Grocy's "recipes_show_ingredient_checkbox": a checkbox in front of each ingredient to tick it off.
    private var showsIngredientCheckbox: Bool { userSettings?.recipesShowIngredientCheckbox ?? false }

    private func readyBinding(_ id: String) -> Binding<Bool> {
        Binding {
            readyIngredients.contains(id)
        } set: { isReady in
            if isReady {
                readyIngredients.insert(id)
            } else {
                readyIngredients.remove(id)
            }
        }
    }

    /// Calories of all ingredients; Grocy calculates them per serving.
    private var summedCalories: Double { ingredientsAll.reduce(0) { $0 + $1.calories } }
    /// Costs of all ingredients for the desired servings.
    private var summedPrice: Double { ingredientsAll.reduce(0) { $0 + $1.costs } }
    private var pricePerServing: Double? {
        if let costsPerServing = fulfilment?.costsPerServing { return costsPerServing }
        return recipe.desiredServings > 0 ? summedPrice / recipe.desiredServings : nil
    }
    private var noPriceForOne: Bool { ingredientsAll.contains { $0.costs.isZero } }
    private var enoughInStock: Bool { ingredientsAll.allSatisfy(\.needFulfilled) }

    private var producedProduct: MDProduct? {
        guard let productID = recipe.productID else { return nil }
        return mdProducts.first { $0.id == productID }
    }

    private func quantityUnit(_ id: Int?) -> MDQuantityUnit? {
        guard let id else { return nil }
        return mdQuantityUnits.first { $0.id == id }
    }

    /// Grocy returns the amount in the product's stock unit. Shows it in the ingredient's own unit when a conversion exists.
    private func displayAmount(for ingredient: RecipePosResolvedElement) -> (amount: Double, unit: MDQuantityUnit?) {
        RecipeAmountConversion.displayAmount(for: ingredient, products: mdProducts, quantityUnits: mdQuantityUnits, conversions: mdQuantityUnitConversions)
    }

    // MARK: Actions

    func updateRecipe() async {
        isProcessing = true
        do {
            try recipe.modelContext?.save()
            try await grocyVM.putMDObjectWithID(object: .recipes, id: initialRecipe.id, content: recipe)
            GrocyLogger.info("Recipe \(recipe.name) amount update successful.")
            await updateData()
            errorMessage = nil
        } catch {
            GrocyLogger.error("Recipe \(recipe.name) amount update failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
        isProcessing = false
    }

    func consumeAllIngredientsNeeded() async {
        isProcessing = true
        do {
            try await grocyVM.consumeRecipe(recipeID: recipe.id)
            GrocyLogger.info("Consume all ingredients of recipe \(recipe.name) successful.")
            await updateData()
            await grocyVM.requestData(additionalObjects: [.stock, .volatileStock])
            errorMessage = nil
        } catch {
            GrocyLogger.error("Consume all ingredients of recipe \(recipe.name) failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
        isProcessing = false
    }

    func addMissingToShoppingList(excludedProductIds: [Int]) async {
        isProcessing = true
        do {
            try await grocyVM.addNotFulfilledProductsToShoppinglist(recipeID: recipe.id, content: RecipeAddToShLModel(excludedProductIds: excludedProductIds))
            GrocyLogger.info("Add not fulfilled products to shopping list for recipe \(recipe.name) successful.")
            await updateData()
            await grocyVM.requestData(objects: [.shopping_list])
            errorMessage = nil
        } catch {
            GrocyLogger.error("Add not fulfilled products to shopping list for recipe \(recipe.name) failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
        isProcessing = false
    }

    // MARK: Print

    private var printLocale: Locale { Locale(identifier: grocyVM.localizationKey) }

    private func printIngredient(_ ingredient: RecipePosResolvedElement) -> RecipePrintDocument.Ingredient {
        let amount: String
        if !ingredient.recipeVariableAmount.isEmpty {
            amount = ingredient.recipeVariableAmount
        } else {
            let display = displayAmount(for: ingredient)
            let unitName = display.unit?.getName(amount: display.amount) ?? ""
            amount = unitName.isEmpty ? display.amount.formattedAmount : "\(display.amount.formattedAmount) \(unitName)"
        }
        return RecipePrintDocument.Ingredient(amount: amount, name: ingredient.productName, note: ingredient.note)
    }

    private func printIngredientGroups(_ ingredients: [RecipePosResolvedElement]) -> [RecipePrintDocument.IngredientGroup] {
        ingredients.groupedForDisplay(byProductGroup: userSettings?.recipeIngredientsGroupByProductGroup ?? false).map { group in
            RecipePrintDocument.IngredientGroup(
                name: group.name,
                productGroups: group.productGroups.map { RecipePrintDocument.ProductGroup(name: $0.name, ingredients: $0.ingredients.map(printIngredient)) }
            )
        }
    }

    private func pictureData(of recipe: Recipe) async -> Data? {
        guard let pictureFileName = recipe.pictureFileName, !pictureFileName.isEmpty else { return nil }
        do {
            return try await grocyVM.getPicture(.recipePictures, fileName: Data(pictureFileName.utf8).base64EncodedString())
        } catch {
            GrocyLogger.warning("Getting the picture of recipe \(recipe.name) for printing failed. \(error)")
            return nil
        }
    }

    /// The recipe as Grocy prints it: its own ingredients, then each included recipe on a page of its own, with the
    /// ingredients in the amounts this recipe needs.
    private func printDocument() async -> RecipePrintDocument {
        let locale = printLocale
        var facts = [
            RecipePrintDocument.Fact(label: PrintHTML.string("Servings", locale: locale), value: recipe.desiredServings.formattedAmount),
            RecipePrintDocument.Fact(
                label: PrintHTML.string("Energy", locale: locale),
                value: "\(summedCalories.formattedEnergy) kcal \(PrintHTML.string("per serving", locale: locale))"
            ),
        ]
        if grocyVM.systemConfig?.featureFlagStockPriceTracking != false {
            facts.append(RecipePrintDocument.Fact(label: PrintHTML.string("Costs", locale: locale), value: grocyVM.getFormattedCurrency(amount: summedPrice)))
        }
        var parts = [
            RecipePrintDocument.Part(
                name: recipe.name,
                pictureData: await pictureData(of: recipe),
                facts: facts,
                ingredientGroups: printIngredientGroups(ingredientsAll.filter { !$0.isNestedRecipePos }),
                preparationHTML: recipe.recipeDescription
            )
        ]
        let nestedIngredients = Dictionary(grouping: ingredientsAll.filter(\.isNestedRecipePos), by: \.childRecipeID)
        let includedRecipes = nestedIngredients.keys
            .compactMap { id in recipes.first { $0.id == id } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for includedRecipe in includedRecipes {
            var includedFacts: [RecipePrintDocument.Fact] = []
            if let nesting = nestings.first(where: { $0.includesRecipeID == includedRecipe.id }) {
                includedFacts.append(RecipePrintDocument.Fact(label: PrintHTML.string("Servings", locale: locale), value: nesting.servings.formattedAmount))
            }
            parts.append(
                RecipePrintDocument.Part(
                    name: includedRecipe.name,
                    pictureData: await pictureData(of: includedRecipe),
                    facts: includedFacts,
                    ingredientGroups: printIngredientGroups(nestedIngredients[includedRecipe.id] ?? []),
                    preparationHTML: includedRecipe.recipeDescription
                )
            )
        }
        return RecipePrintDocument(parts: parts, locale: locale)
    }

    private func printRecipe() async {
        isPrinting = true
        isPreparingPrint = true
        defer {
            isPrinting = false
            isPreparingPrint = false
        }
        do {
            let document = await printDocument()
            try await HTMLPrinter.print(html: document.html(), jobName: recipe.name) { isPreparingPrint = false }
            errorMessage = nil
        } catch {
            GrocyLogger.error("Printing recipe \(recipe.name) failed. \(error)")
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Body

    /// A grouped Form on macOS (like the app's other detail and form screens there, with values in a trailing column);
    /// an inset grouped List on iOS, where it supports pull to refresh.
    private var container: some View {
        Group {
            #if os(macOS)
                Form {
                    listContent
                }
                .formStyle(.grouped)
            #else
                List {
                    listContent
                }
                .listStyle(.insetGrouped)
            #endif
        }
        // Measured on the list: in a row, containerRelativeFrame resolves against the row, which made the picture a thin strip.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            visibleHeight = height
        }
    }

    private var headerPictureHeight: CGFloat {
        guard visibleHeight > 0 else { return Sizes.recipeHeaderPictureMaxHeight }
        return min(visibleHeight * Sizes.recipeHeaderPictureViewportShare, Sizes.recipeHeaderPictureMaxHeight)
    }

    @ViewBuilder
    private var listContent: some View {
        if grocyVM.failedToLoadObjects.contains(where: { dataToUpdate.contains($0) }) {
            ServerProblemView()
                .listRowBackground(Color.clear)
        }

        if let pictureFileName = recipe.pictureFileName, !pictureFileName.isEmpty {
            Section {
                Color.clear
                    // At most a share of the visible height, so it doesn't fill the screen in landscape.
                    .frame(maxWidth: .infinity)
                    .frame(height: headerPictureHeight)
                    .overlay {
                        PictureView(pictureFileName: pictureFileName, pictureType: .recipePictures, maxPointSize: Sizes.pictureLargeMaxSize)
                            .scaledToFill()
                    }
                    #if os(macOS)
                        // The grouped Form keeps the row insets on macOS, so round the picture like its group.
                        .clipShape(RoundedRectangle(cornerRadius: Sizes.recipeThumbnailCornerRadius, style: .continuous))
                    #else
                        .clipped()
                    #endif
                    .listRowInsets(EdgeInsets())
                    .accessibilityHidden(true)
            }
        }

        if let errorMessage {
            ErrorMessageView(errorMessage: errorMessage)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }

        overviewSection

        ForEach(groupedIngredients, id: \.name) { group in
            Section {
                ForEach(group.productGroups, id: \.name) { productGroup in
                    if !productGroup.name.isEmpty {
                        Text(productGroup.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(productGroup.ingredients, id: \.id) { ingredient in
                        ingredientRow(ingredient)
                    }
                }
            } header: {
                if group.name.isEmpty {
                    Text("Ingredients")
                } else {
                    Text(group.name)
                }
            }
        }

        if !nestings.isEmpty {
            Section("Included recipes") {
                ForEach(nestings, id: \.id) { nesting in
                    if let includedRecipe = recipes.first(where: { $0.id == nesting.includesRecipeID }) {
                        NavigationLink {
                            RecipeView(initialRecipe: includedRecipe)
                        } label: {
                            LabeledContent {
                                Text(nesting.servings.formattedAmount)
                            } label: {
                                Label(includedRecipe.name, systemImage: MySymbols.recipe)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
        }

        if !recipe.recipeDescription.isEmpty {
            Section("Preparation") {
                HTMLPreviewView(htmlContent: $recipe.recipeDescription)
            }
        }
    }

    @ViewBuilder
    private func ingredientRow(_ ingredient: RecipePosResolvedElement) -> some View {
        let display = displayAmount(for: ingredient)
        let isReady = readyIngredients.contains(ingredient.miseEnPlaceID)
        let row = RecipeIngredientRowView(
            recipePos: ingredient,
            amount: display.amount,
            quantityUnit: display.unit,
            stockQuantityUnit: quantityUnit(mdProducts.first { $0.id == ingredient.productID }?.quIDStock),
            nestedRecipeName: ingredient.isNestedRecipePos ? recipes.first { $0.id == ingredient.childRecipeID }?.name : nil,
            isDone: showsIngredientCheckbox && isReady
        )
        if showsIngredientCheckbox {
            Toggle(isOn: readyBinding(ingredient.miseEnPlaceID)) {
                row
            }
            #if os(macOS)
                .toggleStyle(.checkbox)
            #else
                .toggleStyle(.miseEnPlace)
            #endif
        } else {
            row
        }
    }

    var body: some View {
        container
            .navigationTitle(recipe.name)
            .actionFailureAlert()
            #if os(iOS)
                .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        #if os(macOS)
                            openWindow(id: AppWindow.cooking, value: recipe.id)
                        #else
                            showCooking = true
                        #endif
                    } label: {
                        Label("Start cooking", systemImage: MySymbols.cooking)
                            .macHelp("Start cooking")
                    }
                    .buttonStyle(.glassProminent)
                }
                ToolbarItemGroup(placement: .automatic) {
                    // Pushed by state, not by a value: the recipe opens from places (calendar, meal plan, stock) whose stacks
                    // don't register the recipe overview's destinations.
                    Button {
                        showEditRecipe = true
                    } label: {
                        Label("Edit recipe", systemImage: MySymbols.edit)
                            .macHelp("Edit recipe")
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    Button {
                        showConsumeAllNeeded.toggle()
                    } label: {
                        Label("Consume all ingredients needed by this recipe", systemImage: MySymbols.consume)
                            .macHelp("Consume all ingredients needed by this recipe")
                    }
                    Button {
                        showAddToShLSelection.toggle()
                    } label: {
                        Label("Put missing products on shopping list", systemImage: MySymbols.addToShoppingList)
                            .macHelp("Put missing products on shopping list")
                    }
                    .disabled(enoughInStock)
                    if isPreparingPrint {
                        // In place of the button, so the app doesn't seem frozen while the print is prepared.
                        ProgressView()
                            .accessibilityLabel("Preparing to print…")
                            .macHelp("Preparing to print…")
                    } else {
                        Button {
                            Task { await printRecipe() }
                        } label: {
                            Label("Print", systemImage: MySymbols.print)
                                .macHelp("Print")
                        }
                        .disabled(isPrinting)
                    }
                }
            }
            .navigationDestination(isPresented: $showEditRecipe) {
                RecipeFormView(existingRecipe: recipe)
            }
            // Short title, details in the message, buttons named after the result instead of "Yes"/"No" (HIG).
            .alert(
                "Consume all ingredients needed by this recipe",
                isPresented: $showConsumeAllNeeded,
                actions: {
                    Button("Cancel", role: .cancel) {}
                    // No destructive role: the person chose to consume, this button carries out their intent.
                    Button("Consume") {
                        Task {
                            await consumeAllIngredientsNeeded()
                        }
                    }
                },
                message: {
                    Text(
                        "\(Text("Are you sure you want to consume all ingredients needed by recipe \"\(recipe.name)\" (ingredients marked with \"only check if any amount is in stock\" will be ignored)?"))\n\n\(Text("For ingredients that are only partially in stock, the in stock amount will be consumed."))"
                    )
                }
            )
            #if os(iOS)
                .fullScreenCover(isPresented: $showCooking) {
                    RecipeCookingView(recipe: recipe, readyIngredients: miseEnPlace.binding(for: recipe.id))
                }
            #endif
            .sheet(isPresented: $showAddToShLSelection) {
                NavigationStack {
                    List {
                        Text("Are you sure you want to put all missing ingredients for recipe \"\(recipe.name)\" on the shopping list?")
                            .font(.headline)

                        Text("Uncheck ingredients to not put them on the shopping list")
                            .font(.subheadline)

                        Section {
                            ForEach($addToShLItems) { $item in
                                Toggle(item.label, isOn: $item.isChecked)
                            }
                        }
                    }
                    .onAppear {
                        addToShLItems = []
                        let missingIngredients = ingredientsAll.filter({
                            !$0.needFulfilled && !$0.needFulfilledWithShoppingList
                        })
                        for ingredient in missingIngredients {
                            addToShLItems.append(
                                AddMissingToShLItem(
                                    id: ingredient.productID,
                                    label: ingredient.productName
                                )
                            )
                        }
                    }
                    .toolbar {
                        ToolbarItem(
                            placement: .cancellationAction,
                            content: {
                                Button(role: .cancel, action: { showAddToShLSelection = false })
                            }
                        )
                        ToolbarItem(
                            placement: .confirmationAction,
                            content: {
                                Button(
                                    role: .confirm,
                                    action: {
                                        var excludedProductIds: [Int] = []
                                        for item in addToShLItems {
                                            if !item.isChecked {
                                                excludedProductIds.append(item.id)
                                            }
                                        }
                                        Task {
                                            await addMissingToShoppingList(excludedProductIds: excludedProductIds)
                                        }
                                        showAddToShLSelection = false
                                    }
                                )
                            }
                        )
                    }
                }
            }
            // File > Print (⌘P) prints the recipe.
            .focusedSceneValue(\.printAction, isPrinting ? nil : PrintAction { Task { await printRecipe() } })
            .sensoryFeedback(.selection, trigger: readyIngredients)
            .task {
                await updateData()
            }
            .refreshable {
                await grocyVM.refresh { await updateData() }
            }
    }
}

// MARK: - Overview

extension RecipeView {
    @ViewBuilder
    private var fulfilmentLabel: some View {
        if enoughInStock {
            Label {
                Text("Enough in stock")
            } icon: {
                Image(systemName: MySymbols.fulfilled)
                    .foregroundStyle(Color(.GrocyColors.grocyGreen))
            }
        } else if fulfilment?.needFulfilledWithShoppingList == true {
            Label {
                Text("Not enough in stock, \(fulfilment?.missingProductsCount ?? 0) ingredient missing but already on the shopping list")
            } icon: {
                Image(systemName: MySymbols.partiallyFulfilled)
                    .foregroundStyle(Color(.GrocyColors.grocyYellow))
            }
        } else {
            Label {
                Text("Not enough in stock, \(fulfilment?.missingProductsCount ?? ingredientsAll.filter { !$0.needFulfilled }.count) ingredient missing")
            } icon: {
                Image(systemName: MySymbols.notFulfilled)
                    .foregroundStyle(Color(.GrocyColors.grocyRed))
            }
        }
    }

    /// A row title with a help button behind the title.
    private func labelWithHelp(_ title: LocalizedStringKey, systemImage: String, help: LocalizedStringKey) -> some View {
        Label {
            HStack {
                Text(title)
                FieldDescription(description: help)
            }
        } icon: {
            Image(systemName: systemImage)
        }
    }

    private var overviewSection: some View {
        Section {
            if !ingredientsAll.isEmpty {
                fulfilmentLabel
            }

            MyDoubleStepper(
                amount: $recipe.desiredServings,
                description: "Desired servings",
                systemImage: MySymbols.servings
            )
            .onChange(of: recipe.desiredServings) {
                Task { await updateRecipe() }
            }

            LabeledContent {
                Text(recipe.baseServings.formattedAmount)
            } label: {
                labelWithHelp("Servings", systemImage: MySymbols.servings, help: "The ingredients listed here result in this amount of servings")
            }

            LabeledContent {
                Text("\(summedCalories.formattedEnergy) kcal")
                    .monospacedDigit()
            } label: {
                labelWithHelp("Energy", systemImage: MySymbols.energy, help: "per serving")
            }

            if let dueScore = fulfilment?.dueScore {
                LabeledContent {
                    Text("\(dueScore)")
                        .monospacedDigit()
                } label: {
                    Label("Due score", systemImage: MySymbols.due)
                        .foregroundStyle(.primary)
                }
            }

            if let producedProduct {
                LabeledContent {
                    Text(producedProduct.name)
                } label: {
                    Label("Produces product", systemImage: MySymbols.selfProduction)
                        .foregroundStyle(.primary)
                }
            }

            // The note about missing prices belongs to the costs, so it's in the same row, below the label and the price.
            // Not in the LabeledContent's label: a long label pushes the price out of the trailing column.
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                LabeledContent {
                    VStack(alignment: .trailing, spacing: Spacing.xxSmall) {
                        Text(grocyVM.getFormattedCurrency(amount: summedPrice))
                            .monospacedDigit()
                        if let pricePerServing {
                            Text("\(grocyVM.getFormattedCurrency(amount: pricePerServing)) \(Text("per serving"))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } label: {
                    labelWithHelp(
                        "Costs",
                        systemImage: MySymbols.price,
                        help:
                            "Based on the prices of the default consume rule (Opened first, then first due first, then first in first out) for in stock ingredients and on the last price for missing ones"
                    )
                }
                if noPriceForOne {
                    Text("No price information is available for at least one ingredient")
                        .font(.caption)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                        .padding(.leading, rowIconWidth + Spacing.medium)
                }
            }
        }
        // One icon column for all rows, also for the Labels inside the stepper and the costs row.
        .labelStyle(.rowIcon)
        // The List tints the icons of some rows with the accent color; keep all row icons in the text color, in one color each.
        .listItemTint(Color.primary)
        .symbolRenderingMode(.monochrome)
    }
}

// MARK: - Preview

#Preview(traits: .previewData) {
    NavigationStack {
        RecipeView(initialRecipe: Recipe(name: "Recipe 1", recipeDescription: "<h1>Hello</h1>"))
    }
}

#Preview("Recipe with ingredients", traits: .previewData) {
    @Previewable @Query(filter: #Predicate<Recipe> { $0.id == 1 }) var recipes: Recipes
    NavigationStack {
        if let recipe = recipes.first {
            RecipeView(initialRecipe: recipe)
        }
    }
}
