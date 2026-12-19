//
//  RecipeFormView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 12.01.26.
//

import SwiftData
import SwiftUI

enum RecipeFormInteraction: Hashable, Identifiable {
    case editIngredient(ingredient: RecipePos, recipe: Recipe)
    case editNesting(nesting: RecipeNesting, recipeID: Int)

    var id: Self { self }
}

struct RecipeFormView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    @Query var mdProducts: MDProducts
    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query var recipes: Recipes

    @Environment(\.dismiss) var dismiss

    @AppStorage("useAppleIntelligence") private var useAppleIntelligence: Bool = true
    @AppStorage("localizationKey") private var localizationKey: String = "en"

    @State private var isProcessing: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil
    @State private var isPictureExpanded: Bool = false
    @State private var isPreparationExpanded: Bool = false

    @State private var continueEditing: Bool = false

    @State private var showAddRecipeIngredient: Bool = false
    /// The ingredient or included recipe edited in a sheet on the Mac.
    @State private var interactionToEdit: RecipeFormInteraction?
    @State private var showAddNestedRecipe: Bool = false
    @State private var showPreparationEditor: Bool = false
    /// The preparation before it was split into steps or written with Apple Intelligence, so that can be undone.
    @State private var preparationBeforeChange: String?
    @State private var preparationWritingTask: Task<Void, Never>?
    @State private var writtenStepCount: Int = 0
    @State private var preparationWritingError: String?
    @State private var showReplacePreparationConfirmation: Bool = false
    @State private var showRewritePreparation: Bool = false
    /// The changes the person asks Apple Intelligence to make to the preparation, e.g. "make it vegetarian".
    @State private var rewriteRequest: String = ""

    @State private var existingRecipe: Recipe?
    @State private var recipe: Recipe
    @State private var createdRecipeID: Int? = nil
    @State private var userfieldChanges = UserfieldChanges()

    var groupedRecipes: [String: [RecipePos]] {
        let sortDescriptor = SortDescriptor<RecipePos>(\.ingredientGroup)
        let predicate = #Predicate<RecipePos> { recipePos in
            recipePos.recipeID == recipe.id
        }

        let descriptor = FetchDescriptor<RecipePos>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        let matchingRecipes = (try? modelContext.fetch(descriptor)) ?? []

        var groupedRecipes: [String: [RecipePos]] = [:]
        for recipePos in matchingRecipes {
            if groupedRecipes[recipePos.ingredientGroup] == nil {
                groupedRecipes[recipePos.ingredientGroup] = []
            }
            groupedRecipes[recipePos.ingredientGroup]?.append(recipePos)
        }
        return groupedRecipes
    }

    var nestedRecipes: RecipesNesting {
        let sortDescriptor = SortDescriptor<RecipeNesting>(\.recipeID)
        let predicate = #Predicate<RecipeNesting> { nesting in
            nesting.recipeID == recipe.id
        }

        let descriptor = FetchDescriptor<RecipeNesting>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    @State private var isFormCorrect: Bool = false
    private func checkFormCorrect() -> Bool {
        let foundRecipe = recipes.first(where: { $0.name == recipe.name })
        return !(recipe.name.isEmpty || (foundRecipe != nil && foundRecipe!.id != recipe.id)) && recipe.baseServings > 0
    }

    init(existingRecipe: Recipe? = nil) {
        _existingRecipe = State(initialValue: existingRecipe)
        _recipe = State(initialValue: existingRecipe ?? Recipe())
    }

    private let dataToUpdate: [ObjectEntities] = [.products, .recipes_nestings, .recipes_pos, .quantity_units, .quantity_unit_conversions, .userfields]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func finishForm() {
        dismiss()
    }

    private func saveRecipe() async {
        isProcessing = true
        isSuccessful = nil
        do {
            try recipe.modelContext?.save()
            if existingRecipe == nil {
                let successfulCreationMessage = try await grocyVM.postMDObject(object: .recipes, content: recipe)
                createdRecipeID = successfulCreationMessage.createdObjectID
                recipe.id = successfulCreationMessage.createdObjectID
            } else {
                try await grocyVM.putMDObjectWithID(object: .recipes, id: recipe.id, content: recipe)
            }
            try await grocyVM.saveUserfields(entity: ObjectEntities.recipes.rawValue, objectID: createdRecipeID ?? recipe.id, changes: userfieldChanges)
            GrocyLogger.info("Recipe \(recipe.name) successful.")
            await grocyVM.requestData(objects: [.recipes])
            isSuccessful = true
        } catch {
            GrocyLogger.error("Recipe \(recipe.name) failed. \(error)")
            isSuccessful = false
            if let apiError = error as? APIError {
                errorMessage = apiError.displayMessage
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isProcessing = false
    }

    private func deleteNesting(nestingToDelete: RecipeNesting) async {
        do {
            try await grocyVM.deleteMDObject(object: .recipes_nestings, id: nestingToDelete.id)
            GrocyLogger.info("Deleting recipe nesting was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting recipe nesting failed. \(error)")
            reportActionFailure("Couldn't delete the included recipe", error)
        }
    }

    private func deleteIngredient(ingredientToDelete: RecipePos) async {
        do {
            try await grocyVM.deleteMDObject(object: .recipes_pos, id: ingredientToDelete.id)
            GrocyLogger.info("Deleting ingredient was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting ingredient failed. \(error)")
            reportActionFailure("Couldn't delete the ingredient", error)
        }
    }

    // MARK: - Preparation

    private var canWritePreparation: Bool {
        useAppleIntelligence && AppleIntelligenceStatus.isAppleIntelligenceAvailable
    }

    /// The ingredients and included recipes, one line each, for writing the preparation.
    private var ingredientLines: [String] {
        let ingredients = groupedRecipes.sorted(by: { $0.key < $1.key }).flatMap { (groupName, ingredients) in
            ingredients.compactMap { ingredient -> String? in
                guard let product = mdProducts.first(where: { $0.id == ingredient.productID }) else { return nil }
                let amount = RecipeAmountConversion.displayAmount(
                    forStored: ingredient.amount,
                    quID: ingredient.quID,
                    onlyCheckSingleUnitInStock: ingredient.onlyCheckSingleUnitInStock,
                    product: product,
                    conversions: mdQuantityUnitConversions
                )
                let amountText: String
                if ingredient.variableAmount.isEmpty {
                    let unit = mdQuantityUnits.first(where: { $0.id == ingredient.quID })?.getName(amount: amount) ?? ""
                    amountText = [amount.formattedAmount, unit].filter { !$0.isEmpty }.joined(separator: " ")
                } else {
                    // A variable amount is shown without a unit, like Grocy 4.8.0 does everywhere.
                    amountText = ingredient.variableAmount
                }
                var line = [amountText, product.name].filter { !$0.isEmpty }.joined(separator: " ")
                if !ingredient.note.isEmpty {
                    line += " (\(ingredient.note))"
                }
                return groupName.isEmpty ? line : "\(groupName): \(line)"
            }
        }
        let included = nestedRecipes.compactMap { nesting in
            recipes.first(where: { $0.id == nesting.includesRecipeID }).map { "Included recipe: \($0.name)" }
        }
        return ingredients + included
    }

    private func splitPreparationIntoSteps() {
        guard let structured = RecipePreparationFormat.structuredHTML(fromHTML: recipe.recipeDescription) else { return }
        preparationBeforeChange = recipe.recipeDescription
        recipe.recipeDescription = structured
    }

    private func writePreparation() {
        let name = recipe.name
        let servings = recipe.baseServings
        let ingredients = ingredientLines
        let languageCode = Locale(identifier: localizationKey).language.languageCode?.identifier ?? "en"
        runPreparationWriting { onProgress in
            try await RecipePreparationWriter.write(
                name: name,
                servings: servings,
                ingredients: ingredients,
                languageCode: languageCode,
                onProgress: onProgress
            )
        }
    }

    private func rewritePreparation() {
        let request = rewriteRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        let steps = RecipePreparationFormat.steps(fromHTML: recipe.recipeDescription)
        let name = recipe.name
        let servings = recipe.baseServings
        let ingredients = ingredientLines
        rewriteRequest = ""
        runPreparationWriting { onProgress in
            try await RecipePreparationWriter.rewrite(
                steps: steps,
                request: request,
                name: name,
                servings: servings,
                ingredients: ingredients,
                onProgress: onProgress
            )
        }
    }

    /// Runs `generate`, which writes the preparation with Apple Intelligence, and shows the steps while they're written.
    /// The preparation before can be restored with Undo; on an error it's restored right away.
    private func runPreparationWriting(_ generate: @escaping (_ onProgress: ([RecipePreparationStep]) -> Void) async throws -> String) {
        let previous = recipe.recipeDescription
        let name = recipe.name
        preparationWritingError = nil
        writtenStepCount = 0
        isPreparationExpanded = true
        preparationWritingTask = Task {
            do {
                let html = try await generate { steps in
                    guard !Task.isCancelled, !steps.isEmpty else { return }
                    writtenStepCount = steps.count
                    recipe.recipeDescription = RecipePreparationFormat.html(steps: steps)
                }
                recipe.recipeDescription = html
                GrocyLogger.info("Writing the preparation of recipe \(name) with Apple Intelligence was successful.")
            } catch is CancellationError {
                GrocyLogger.info("Writing the preparation of recipe \(name) was stopped.")
            } catch {
                GrocyLogger.error("Writing the preparation of recipe \(name) failed. \(error)")
                preparationWritingError = error.localizedDescription
                recipe.recipeDescription = previous
            }
            if recipe.recipeDescription != previous {
                preparationBeforeChange = previous
            }
            preparationWritingTask = nil
        }
    }

    @ViewBuilder
    private var preparationActions: some View {
        if let preparationWritingTask {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                AppleIntelligenceSymbol(isActive: true)
                VStack(alignment: .leading, spacing: Spacing.hairline) {
                    Text("Writing the preparation")
                    Text("\(writtenStepCount) steps")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(writtenStepCount)))
                }
                Spacer(minLength: Spacing.small)
                Button("Stop") {
                    preparationWritingTask.cancel()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .animation(.default, value: writtenStepCount)
        } else {
            if RecipePreparationFormat.structuredHTML(fromHTML: recipe.recipeDescription) != nil {
                Button(action: splitPreparationIntoSteps) {
                    Label("Split into steps", systemImage: MySymbols.splitIntoSteps)
                }
            }
            if canWritePreparation {
                Button(
                    action: {
                        if recipe.recipeDescription.strippingHTML.collapsingWhitespace.isEmpty {
                            writePreparation()
                        } else {
                            showReplacePreparationConfirmation = true
                        }
                    },
                    label: {
                        Label {
                            Text("Write with Apple Intelligence")
                        } icon: {
                            AppleIntelligenceSymbol()
                        }
                    }
                )
                .disabled(recipe.name.isEmpty)
                .confirmationDialog(
                    "Replace the preparation?",
                    isPresented: $showReplacePreparationConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Replace", role: .destructive, action: writePreparation)
                } message: {
                    Text("Apple Intelligence writes new steps from the name and the ingredients. You can undo it until you save.")
                }
            }
            if canWritePreparation, !RecipePreparationFormat.steps(fromHTML: recipe.recipeDescription).isEmpty {
                Button(
                    action: {
                        showRewritePreparation = true
                    },
                    label: {
                        Label {
                            Text("Rewrite with Apple Intelligence")
                        } icon: {
                            AppleIntelligenceSymbol()
                        }
                    }
                )
                .alert("Rewrite the preparation", isPresented: $showRewritePreparation) {
                    TextField("Changes", text: $rewriteRequest, prompt: Text("Make it vegetarian"))
                    Button("Cancel", role: .cancel) {
                        rewriteRequest = ""
                    }
                    Button("Rewrite", action: rewritePreparation)
                        .disabled(rewriteRequest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } message: {
                    Text("Describe what Apple Intelligence should change, e.g. use the oven instead of the pan. The ingredients list stays as it is.")
                }
            }
            if let preparationBeforeChange {
                Button(
                    action: {
                        recipe.recipeDescription = preparationBeforeChange
                        self.preparationBeforeChange = nil
                    },
                    label: {
                        Label("Undo", systemImage: MySymbols.undo)
                    }
                )
            }
        }
        if let preparationWritingError {
            Text(preparationWritingError)
                .font(.footnote)
                .foregroundStyle(Color(.GrocyColors.grocyRed))
        }
    }

    /// The form of an ingredient or included recipe: pushed on iPhone and iPad, in a sheet on the Mac.
    @ViewBuilder
    private func interactionForm(_ interaction: RecipeFormInteraction) -> some View {
        switch interaction {
        case .editIngredient(let ingredient, let recipe):
            RecipeIngredientFormView(existingIngredient: ingredient, recipe: recipe)
        case .editNesting(let nesting, let recipeID):
            NestedRecipeFormView(existingRecipeNesting: nesting, recipeID: recipeID)
        }
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage = errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }
            MyTextField(
                textToEdit: $recipe.name,
                description: "Name",
                prompt: "Required",
                isCorrect: $isFormCorrect,
                leadingIcon: MySymbols.name,
                emptyMessage: "A name is required",
                errorMessage: "Name already exists"
            )
            .onChange(of: recipe.name) {
                isFormCorrect = checkFormCorrect()
            }
            MyDoubleStepper(
                amount: $recipe.baseServings,
                description: "Servings",
                descriptionInfo: "The ingredients listed here result in this amount of servings",
                minAmount: 0.0000001,
                systemImage: MySymbols.amount
            )

            MyToggle(
                isOn: $recipe.notCheckShoppinglist,
                description: "Do not check against the shopping list when adding missing items to it",
                descriptionInfo:
                    "By default the amount to be added to the shopping list is \"needed amount - stock amount - shopping list amount\" - when this is enabled, it is only checked against the stock amount, not against what is already on the shopping list",
                icon: MySymbols.shoppingList,
            )

            ProductField(
                productID: $recipe.productID,
                description: "Produces product",
                descriptionInfo: "When a product is selected, one unit (per serving in stock quantity unit) will be added to stock on consuming this recipe"
            )

            if existingRecipe != nil {
                Section(
                    content: {
                        ForEach(groupedRecipes.sorted(by: { $0.key < $1.key }), id: \.key) { (groupName, ingredients) in
                            Section {
                                ForEach(ingredients, id: \.id) { ingredient in
                                    FormItemRow(
                                        value: RecipeFormInteraction.editIngredient(ingredient: ingredient, recipe: recipe),
                                        onEdit: { interactionToEdit = .editIngredient(ingredient: ingredient, recipe: recipe) },
                                        onDelete: { Task { await deleteIngredient(ingredientToDelete: ingredient) } }
                                    ) {
                                        RecipeFormIngredientRowView(
                                            recipePos: ingredient,
                                            product: mdProducts.first(where: { $0.id == ingredient.productID }),
                                            quantityUnit: mdQuantityUnits.first(where: { $0.id == ingredient.quID }),
                                            quantityUnitConversions: mdQuantityUnitConversions
                                        )
                                    }
                                }
                            } header: {
                                if !groupName.isEmpty {
                                    Text(groupName)
                                        .font(.headline)
                                        .italic()
                                }
                            }
                        }
                    },
                    header: {
                        VStack(alignment: .leading) {
                            HStack(alignment: .top) {
                                Text("Ingredients list")
                                Spacer()
                                Button(
                                    action: {
                                        showAddRecipeIngredient.toggle()
                                    },
                                    label: {
                                        Label("Add", systemImage: MySymbols.new)
                                    }
                                )
                            }
                        }
                    }
                )

                Section(
                    content: {
                        ForEach(nestedRecipes.sorted(by: { $0.recipeID < $1.recipeID }), id: \.id) { nesting in
                            FormItemRow(
                                value: RecipeFormInteraction.editNesting(nesting: nesting, recipeID: nesting.includesRecipeID),
                                onEdit: { interactionToEdit = .editNesting(nesting: nesting, recipeID: nesting.includesRecipeID) },
                                onDelete: { Task { await deleteNesting(nestingToDelete: nesting) } }
                            ) {
                                NestedRecipeRowView(nesting: nesting, recipe: recipes.first(where: { $0.id == nesting.includesRecipeID }))
                            }
                        }
                    },
                    header: {
                        VStack(alignment: .leading) {
                            HStack(alignment: .top) {
                                Text("Included recipes")
                                Spacer()
                                Button(
                                    action: {
                                        showAddNestedRecipe.toggle()
                                    },
                                    label: {
                                        Label("Add", systemImage: MySymbols.new)
                                    }
                                )
                            }
                        }
                    }
                )

                Section {
                    DisclosureGroup(
                        isExpanded: $isPictureExpanded,
                        content: {
                            RecipePictureView(existingRecipe: recipe, pictureFileName: $recipe.pictureFileName)
                        },
                        label: {
                            Label("Picture", systemImage: MySymbols.picture)
                                .foregroundStyle(.primary)
                        }
                    )
                }
            }

            Section {
                DisclosureGroup(
                    isExpanded: $isPreparationExpanded,
                    content: {
                        // The preview is as tall as its content and scrolls with the form.
                        HTMLPreviewView(htmlContent: $recipe.recipeDescription)

                        Button(action: {
                            // Edits in the editor can't be undone by restoring an older preparation.
                            preparationBeforeChange = nil
                            showPreparationEditor.toggle()
                        }) {
                            Label("Edit", systemImage: MySymbols.editPreparation)
                        }
                        .disabled(preparationWritingTask != nil)

                        preparationActions
                    },
                    label: {
                        Label("Preparation", systemImage: MySymbols.steps)
                            .foregroundStyle(.primary)
                    }
                )
            }
            UserfieldsSection(entity: ObjectEntities.recipes.rawValue, objectID: existingRecipe?.id, changes: $userfieldChanges)
        }
        .formStyle(.grouped)
        #if os(macOS)
            .sheet(item: $interactionToEdit) { interaction in
                NavigationStack {
                    interactionForm(interaction)
                }
                .presentationSizing(.form)
            }
        #else
            .navigationDestination(for: RecipeFormInteraction.self) { interaction in
                interactionForm(interaction)
            }
        #endif
        .task {
            await updateData()
            self.isFormCorrect = checkFormCorrect()
        }
        .navigationTitle(existingRecipe == nil ? "Create recipe" : "Edit recipe")
        .actionFailureAlert()
        .sheet(
            isPresented: $showAddRecipeIngredient,
            content: {
                NavigationStack {
                    RecipeIngredientFormView(recipe: recipe)
                }
                #if os(macOS)
                    .presentationSizing(.form)
                #endif
            }
        )
        .sheet(
            isPresented: $showAddNestedRecipe,
            content: {
                NavigationStack {
                    NestedRecipeFormView(recipeID: recipe.id)
                }
                #if os(macOS)
                    .presentationSizing(.form)
                #endif
            }
        )
        .sheet(
            isPresented: $showPreparationEditor,
            content: {
                RecipePreparationEditorView(htmlContent: $recipe.recipeDescription)
            }
        )
        .toolbar(content: {
            if existingRecipe == nil || continueEditing == true {
                ToolbarItem(
                    placement: .cancellationAction,
                    content: {
                        Button(
                            role: .cancel,
                            action: {
                                finishForm()
                            }
                        )
                        .keyboardShortcut(.cancelAction)
                    }
                )
            }
            ToolbarItemGroup(
                placement: .confirmationAction,
                content: {
                    Button(
                        role: .confirm,
                        action: {
                            continueEditing = false
                            Task {
                                await saveRecipe()
                            }
                        },
                        label: {
                            // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                            // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                            Label("Save & return to recipes", systemImage: isProcessing ? MySymbols.progress : MySymbols.save)
                                .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                                .labelStyle(.titleAndIcon)
                        }
                    )
                    .disabled(!isFormCorrect || isProcessing || preparationWritingTask != nil)
                    .keyboardShortcut(.defaultAction)

                    if existingRecipe == nil {
                        Button(
                            role: .confirm,
                            action: {
                                continueEditing = true
                                Task {
                                    await saveRecipe()
                                }
                            },
                            label: {
                                // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                                // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                                Label("Save & continue", systemImage: isProcessing ? MySymbols.progress : MySymbols.forward)
                                    .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                                    .labelStyle(.titleAndIcon)
                            }
                        )
                        .disabled(!isFormCorrect || isProcessing || preparationWritingTask != nil)
                    }
                }
            )
        })
        .onChange(of: isSuccessful) {
            guard isSuccessful == true else { return }
            if continueEditing,
                let createdID = createdRecipeID,
                let found = recipes.first(where: { $0.id == createdID })
            {
                existingRecipe = found
                recipe = found
            } else if !continueEditing {
                finishForm()
            }
        }
        .onDisappear {
            preparationWritingTask?.cancel()
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview("Create", traits: .previewData) {
    NavigationStack {
        RecipeFormView()
    }
}

#Preview("Edit", traits: .previewData) {
    NavigationStack {
        RecipeFormView(existingRecipe: Recipe(name: "Recipe"))
    }
}
