//
//  RecipeImportView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.04.26.
//

import SwiftData
import SwiftUI
import Translation

enum RecipeImportInteraction: Hashable, Identifiable {
    case editIngredient(id: UUID)

    var id: Self { self }
}

/// Imports a recipe from a website (schema.org/Recipe JSON-LD) as a Grocy recipe,
/// with the ingredients linked to products and the preparation saved as numbered steps.
struct RecipeImportView: View {
    @Environment(\.locale) private var locale
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss
    /// The ingredient edited in a sheet on the Mac, whose forms have no sub-pages.
    @State private var interactionToEdit: RecipeImportInteraction?

    @Query(sort: \MDProduct.name, order: .forward) var mdProducts: MDProducts
    @Query(sort: \MDQuantityUnit.id, order: .forward) var mdQuantityUnits: MDQuantityUnits
    @Query var mdQuantityUnitConversions: MDQuantityUnitConversions
    @Query var recipes: Recipes

    @State private var session: RecipeImportSession
    @AppStorage("useAppleIntelligence") private var useAppleIntelligence: Bool = true
    @State private var isNameCorrect: Bool = false
    @FocusState private var isURLFieldFocused: Bool

    init(url: String = "") {
        _session = State(initialValue: RecipeImportSession(url: url))
    }

    private var mapper: RecipeImportMapper {
        RecipeImportMapper(products: mdProducts, quantityUnits: mdQuantityUnits, conversions: mdQuantityUnitConversions, productAliases: session.productAliases)
    }

    private func checkNameCorrect() -> Bool {
        guard let name = session.draft?.name, !name.isEmpty else { return false }
        return !recipes.contains(where: { $0.name == name })
    }

    private func finishForm() {
        session.cancel()
        dismiss()
    }

    private func startLoading() {
        isURLFieldFocused = false
        session.startLoading(grocyVM: grocyVM, useAppleIntelligence: useAppleIntelligence, mapper: { mapper })
    }

    private func languageName(_ language: Locale.Language) -> String {
        language.languageCode.flatMap { locale.localizedString(forLanguageCode: $0.identifier) } ?? language.minimalIdentifier
    }

    // MARK: - Body

    /// An ingredient's form, which edits the draft directly: pushed on iPhone and iPad, in a sheet on the Mac.
    @ViewBuilder
    private func interactionForm(_ interaction: RecipeImportInteraction) -> some View {
        switch interaction {
        case .editIngredient(let id):
            if let ingredient = session.draft?.ingredients.first(where: { $0.id == id }) {
                RecipeImportIngredientFormView(ingredient: ingredientBinding(id: id, fallback: ingredient))
            }
        }
    }

    /// An ingredient's row: a link on iPhone and iPad, an "Edit…" button on the Mac.
    @ViewBuilder
    private func ingredientLink(for ingredient: ImportedIngredient, groupHeading: String?) -> some View {
        let row = RecipeImportIngredientRowView(
            ingredient: ingredient,
            product: mdProducts.first(where: { $0.id == ingredient.productID }),
            quantityUnit: mdQuantityUnits.first(where: { $0.id == ingredient.quID }),
            isMatching: session.intelligenceProgress?.currentIngredientID == ingredient.id,
            groupHeading: groupHeading
        )
        #if os(macOS)
            LabeledContent {
                Button("Edit…") {
                    interactionToEdit = .editIngredient(id: ingredient.id)
                }
                .disabled(ingredient.isSaved)
            } label: {
                row
            }
        #else
            NavigationLink(value: RecipeImportInteraction.editIngredient(id: ingredient.id)) {
                row
            }
            .disabled(ingredient.isSaved)
        #endif
    }

    var body: some View {
        Form {
            if session.isSuccessful == false, let errorMessage = session.errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }

            urlSection

            if session.isLoading {
                Section {
                    ProgressView("Loading recipe…")
                        .frame(maxWidth: .infinity)
                }
            } else if let draft = session.draft {
                if session.isTranslating {
                    Section {
                        ProgressView("Translating ingredients…")
                            .frame(maxWidth: .infinity)
                    }
                } else if let translationOffer = session.translationOffer {
                    Section {
                        Button(
                            action: session.acceptTranslationOffer,
                            label: {
                                Label("Translate ingredients", systemImage: MySymbols.translate)
                            }
                        )
                    } footer: {
                        Text(
                            "The recipe is in \(languageName(translationOffer.source)), your products are in \(languageName(translationOffer.target)). Translated names find more products. The languages are downloaded once and translated on this device."
                        )
                    }
                }
                if let intelligenceProgress = session.intelligenceProgress {
                    RecipeImportIntelligenceProgressView(progress: intelligenceProgress, onStop: session.stopIntelligenceMatching)
                }
                recipeSections(draft: draftBinding(fallback: draft))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Import recipe")
        #if os(macOS)
            .sheet(item: $interactionToEdit) { interaction in
                NavigationStack {
                    interactionForm(interaction)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                interactionToEdit = nil
                            }
                            .keyboardShortcut(.defaultAction)
                        }
                    }
                }
                .presentationSizing(.form)
            }
        #else
            .navigationDestination(for: RecipeImportInteraction.self) { interaction in
                interactionForm(interaction)
            }
        #endif
        .task {
            await session.updateData(grocyVM: grocyVM)
        }
        .translationTask(session.translationConfiguration) { translationSession in
            await session.translate(with: translationSession, useAppleIntelligence: useAppleIntelligence, mapper: mapper)
        }
        // A product or unit created for one ingredient may fit others too ("Bund" for parsley and chives)
        .onChange(of: mdProducts.map(\.id)) {
            session.fillMissingMatches(mapper: mapper)
        }
        .onChange(of: mdQuantityUnits.map(\.id)) {
            session.fillMissingMatches(mapper: mapper)
        }
        // Connected units can be converted now, so Grocy can check the amounts in stock
        .onChange(of: mdQuantityUnitConversions.map(\.id)) {
            session.refreshConversions(mapper: mapper)
        }
        .sheet(
            isPresented: Binding(get: { session.unitConnections != nil }, set: { if !$0 { session.unitConnections = nil } }),
            content: {
                if let unitConnections = session.unitConnections {
                    NavigationStack {
                        RecipeImportConnectUnitsView(connections: unitConnections)
                    }
                    #if os(macOS)
                        .presentationSizing(.form)
                    #endif
                }
            }
        )
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel, action: finishForm)
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    role: .confirm,
                    action: {
                        Task {
                            await session.saveRecipe(grocyVM: grocyVM, mapper: mapper)
                        }
                    },
                    label: {
                        // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                        // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                        Label("Save", systemImage: session.isProcessing ? MySymbols.progress : MySymbols.save)
                            .symbolEffect(.variableColor.iterative, isActive: session.isProcessing)
                    }
                )
                .disabled(!session.canSave || !(isNameCorrect || session.createdRecipeID != nil))
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: session.draft?.name, initial: true) {
            isNameCorrect = checkNameCorrect()
        }
        .onChange(of: session.isSuccessful) {
            if session.isSuccessful == true {
                finishForm()
            }
        }
        .sensoryFeedback(.success, trigger: session.isSuccessful == true)
        .sensoryFeedback(.error, trigger: session.isSuccessful == false)
    }

    /// A binding to the draft that never force-unwraps it. While a new recipe loads, the draft is `nil`,
    /// but the views of the old one may still read it once while they go away; they get the old draft then.
    private func draftBinding(fallback: RecipeImportDraft) -> Binding<RecipeImportDraft> {
        Binding(
            get: { session.draft ?? fallback },
            set: { newValue in
                if session.draft != nil {
                    session.draft = newValue
                }
            }
        )
    }

    /// A binding to one ingredient, found by its ID rather than its index, which changes when another recipe is loaded.
    private func ingredientBinding(id: UUID, fallback: ImportedIngredient) -> Binding<ImportedIngredient> {
        Binding(
            get: { session.draft?.ingredients.first(where: { $0.id == id }) ?? fallback },
            set: { newValue in
                if let index = session.draft?.ingredients.firstIndex(where: { $0.id == id }) {
                    session.draft?.ingredients[index] = newValue
                }
            }
        )
    }

    // MARK: - Sections

    private var urlSection: some View {
        Section {
            TextField(
                text: $session.urlText,
                prompt: Text(verbatim: "https://example.com/recipe"),
                label: {
                    Label("Website", systemImage: MySymbols.link)
                }
            )
            .focused($isURLFieldFocused)
            .autocorrectionDisabled()
            #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .textContentType(.URL)
            #endif
            .submitLabel(.go)
            .onSubmit {
                startLoading()
            }

            Button(
                action: startLoading,
                label: {
                    Label("Load recipe", systemImage: MySymbols.importRecipe)
                }
            )
            .disabled(session.urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session.isLoading || session.isProcessing)
        } footer: {
            if let loadErrorMessage = session.loadErrorMessage {
                Label {
                    Text(loadErrorMessage)
                } icon: {
                    Image(systemName: MySymbols.warning)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                }
            } else if session.draft == nil {
                Text("The recipe is read from the website's schema.org data, which most recipe websites provide.")
            }
        }
    }

    @ViewBuilder
    private func recipeSections(draft: Binding<RecipeImportDraft>) -> some View {
        Section {
            MyTextField(
                textToEdit: draft.name,
                description: "Name",
                prompt: "Required",
                isCorrect: $isNameCorrect,
                leadingIcon: MySymbols.name,
                emptyMessage: "A name is required",
                errorMessage: "Name already exists"
            )
            .disabled(session.createdRecipeID != nil)

            MyDoubleStepper(
                amount: draft.baseServings,
                description: "Servings",
                descriptionInfo: "The ingredients listed here result in this amount of servings",
                minAmount: 0.0000001,
                systemImage: MySymbols.amount
            )
            .disabled(session.createdRecipeID != nil)
        }

        if let imageURL = draft.wrappedValue.imageURL {
            Section {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: Sizes.recipeThumbnailCornerRadius))
                    case .failure:
                        Image(systemName: MySymbols.picturePlaceholder)
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: Sizes.recipeHeaderPictureMaxHeight)
                .accessibilityHidden(true)

                MyToggle(isOn: draft.importPicture, description: "Import picture", icon: MySymbols.picture)
                    .disabled(session.createdRecipeID != nil)
            }
        }

        Section {
            ForEach(Array(draft.wrappedValue.ingredients.enumerated()), id: \.element.id) { index, ingredient in
                ingredientLink(for: ingredient, groupHeading: groupHeading(at: index, in: draft.wrappedValue.ingredients))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if !ingredient.isSaved {
                            includeButton(for: ingredient, in: draft)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if mapper.canSplit(ingredient, language: draft.wrappedValue.language) {
                            splitButton(for: ingredient, in: draft)
                        }
                    }
                    .contextMenu {
                        #if os(macOS)
                            if !ingredient.isSaved {
                                Button("Edit…", systemImage: MySymbols.edit) {
                                    interactionToEdit = .editIngredient(id: ingredient.id)
                                }
                            }
                        #endif
                        if !ingredient.isSaved {
                            includeButton(for: ingredient, in: draft)
                        }
                        if mapper.canSplit(ingredient, language: draft.wrappedValue.language) {
                            splitButton(for: ingredient, in: draft)
                        }
                    }
            }
        } header: {
            Text("Ingredients list")
        } footer: {
            let missingCount = draft.wrappedValue.ingredientsWithoutProduct.count
            let checkCount = draft.wrappedValue.ingredientsToCheck.count
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                if missingCount > 0 {
                    Text("\(missingCount) ingredients have no product and won't be imported. Select an ingredient to choose or create its product.")
                }
                if checkCount > 0 {
                    Text("\(checkCount) ingredients have a suggested product or unit. Check them before saving.")
                }
            }
        }

        let connections = mapper.unitConnections(in: draft.wrappedValue)
        if !connections.isEmpty {
            Section {
                Button(
                    action: {
                        session.unitConnections = connections
                    },
                    label: {
                        Label("Connect units", systemImage: MySymbols.connectUnit)
                    }
                )
                .disabled(session.isProcessing || session.createdRecipeID != nil && draft.wrappedValue.ingredientsToSave.isEmpty)
            } footer: {
                Text(
                    "\(connections.count) units can't be converted to the stock unit of their product yet, so Grocy only checks whether any amount is in stock. Connect them to check the amounts."
                )
            }
        }

        if !draft.wrappedValue.steps.isEmpty {
            Section {
                ForEach(Array(draft.wrappedValue.steps.enumerated()), id: \.offset) { index, step in
                    RecipeImportStepRowView(
                        number: index + 1,
                        step: step,
                        showsSection: index == 0 || draft.wrappedValue.steps[index - 1].section != step.section
                    )
                }
            } header: {
                Label("Preparation", systemImage: MySymbols.steps)
            } footer: {
                Text("The preparation is saved as numbered steps.")
            }
        }
    }
}

extension RecipeImportView {
    /// Swipe and context menu action that includes or excludes an ingredient.
    fileprivate func includeButton(for ingredient: ImportedIngredient, in draft: Binding<RecipeImportDraft>) -> some View {
        Button(
            action: {
                if let index = draft.wrappedValue.ingredients.firstIndex(where: { $0.id == ingredient.id }) {
                    draft.wrappedValue.ingredients[index].isIncluded.toggle()
                }
            },
            label: {
                if ingredient.isIncluded {
                    Label("Don't import", systemImage: MySymbols.notImported)
                } else {
                    Label("Import", systemImage: MySymbols.importRecipe)
                }
            }
        )
        .tint(ingredient.isIncluded ? .gray : Color(.GrocyColors.grocyGreen))
    }

    /// Swipe and context menu action that splits an ingredient like "Salz und Pfeffer" into one ingredient each,
    /// when it was kept together because a product has the whole name.
    fileprivate func splitButton(for ingredient: ImportedIngredient, in draft: Binding<RecipeImportDraft>) -> some View {
        Button(
            action: {
                withAnimation {
                    mapper.split(ingredientID: ingredient.id, in: &draft.wrappedValue)
                }
            },
            label: {
                Label("Split", systemImage: MySymbols.splitIngredient)
            }
        )
        .tint(Color(.GrocyColors.grocyBlue))
    }
}

// MARK: - Ingredient groups

extension RecipeImportView {
    /// The ingredient's group when it starts one, so the list shows each group's name once.
    fileprivate func groupHeading(at index: Int, in ingredients: [ImportedIngredient]) -> String? {
        let group = ingredients[index].ingredientGroup
        guard !group.isEmpty, index == 0 || ingredients[index - 1].ingredientGroup != group else { return nil }
        return group
    }
}

// MARK: - Step row

private struct RecipeImportStepRowView: View {
    var number: Int
    var step: RecipePreparationStep
    var showsSection: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            if showsSection, let section = step.section {
                Text(section)
                    .font(.headline)
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(number, format: .number)
                    .font(.body.monospacedDigit().bold())
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: Spacing.hairline) {
                    if let title = step.title {
                        Text(title)
                            .font(.subheadline.bold())
                    }
                    Text(step.text)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
#Preview(traits: .previewData) {
    NavigationStack {
        RecipeImportView(url: "https://www.chefkoch.de/rezepte/3349111497722186/Weisser-Spargel-mit-Butter-und-Parmesan.html")
    }
}
