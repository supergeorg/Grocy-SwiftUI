//
//  RecipeImportView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.04.26.
//

import ImageIO
import SwiftData
import SwiftUI
import Translation
import UniformTypeIdentifiers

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

    @State private var urlText: String
    @State private var isLoading: Bool = false
    @State private var loadErrorMessage: String? = nil
    @State private var draft: RecipeImportDraft? = nil
    /// The running load. A new load cancels it, so two loads never fill the draft at the same time.
    @State private var loadTask: Task<Void, Never>? = nil
    /// Apple Intelligence looking for products of ingredients that matched none by name.
    @State private var intelligenceTask: Task<Void, Never>? = nil
    @State private var intelligenceProgress: RecipeImportIntelligenceProgress? = nil
    @AppStorage("useAppleIntelligence") private var useAppleIntelligence: Bool = true
    /// The recipe's and the household's language, when the ingredient names can be translated after downloading the languages.
    @State private var translationOffer: (source: Locale.Language, target: Locale.Language)? = nil
    /// Set to translate with `translationTask`, which asks the person to download the languages.
    @State private var translationConfiguration: TranslationSession.Configuration? = nil
    @State private var isTranslating: Bool = false

    @State private var isNameCorrect: Bool = false
    @State private var isProcessing: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil
    /// Set once the recipe exists on the server, so a failed ingredient doesn't lead to a second recipe.
    @State private var createdRecipeID: Int? = nil
    /// The units to connect in "Connect units", or `nil` while it isn't shown.
    @State private var unitConnections: [RecipeImportUnitConnection]? = nil
    /// The products the person chose for ingredients of earlier imports.
    @State private var productAliases = RecipeImportProductAliases.load()

    @FocusState private var isURLFieldFocused: Bool

    init(url: String = "") {
        _urlText = State(initialValue: url)
    }

    // Locations and product groups are suggested for products created from an ingredient
    private let dataToUpdate: [ObjectEntities] = [.products, .quantity_units, .quantity_unit_conversions, .recipes, .recipes_pos, .locations, .product_groups]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private var mapper: RecipeImportMapper {
        RecipeImportMapper(products: mdProducts, quantityUnits: mdQuantityUnits, conversions: mdQuantityUnitConversions, productAliases: productAliases)
    }

    private func checkNameCorrect() -> Bool {
        guard let name = draft?.name, !name.isEmpty else { return false }
        return !recipes.contains(where: { $0.name == name })
    }

    private func finishForm() {
        loadTask?.cancel()
        stopIntelligenceMatching()
        dismiss()
    }

    // MARK: - Loading

    private var websiteURL: URL? {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), url.scheme == "https" || url.scheme == "http", url.host() != nil else { return nil }
        return url
    }

    /// Starts loading the recipe, unless a load is already running (e.g. "Load recipe" pressed twice).
    private func startLoading() {
        guard !isLoading, !isProcessing else { return }
        guard let url = websiteURL else {
            loadErrorMessage = String(localized: "Enter a website address that starts with http:// or https://.")
            return
        }
        // Set before the task starts: taps arriving before it runs then find a load in progress
        isLoading = true
        stopIntelligenceMatching()
        loadTask?.cancel()
        loadTask = Task { await loadRecipe(from: url) }
    }

    private func loadRecipe(from url: URL) async {
        isURLFieldFocused = false
        isLoading = true
        loadErrorMessage = nil
        draft = nil
        translationOffer = nil
        translationConfiguration = nil
        createdRecipeID = nil
        isSuccessful = nil
        do {
            // Products and units are needed to map the ingredients
            await updateData()
            let parsedRecipes = try await RecipeParser.fetch(from: url)
            try Task.checkCancellation()
            guard let parsedRecipe = parsedRecipes.first else { throw RecipeParserError.noRecipeFound }
            var newDraft = mapper.draft(from: parsedRecipe)
            if newDraft.sourceURL == nil {
                newDraft.sourceURL = url
                newDraft.preparationHTML = RecipePreparationFormat.html(introduction: parsedRecipe.schemaDescription, steps: newDraft.steps, sourceURL: url)
            }
            draft = newDraft
            isNameCorrect = checkNameCorrect()
            GrocyLogger.info("Loading recipe from \(url.host() ?? "website") was successful.")
            await translateIngredients()
            try Task.checkCancellation()
            startIntelligenceMatching()
        } catch is CancellationError {
            GrocyLogger.info("Loading recipe from \(url.host() ?? "website") was cancelled.")
        } catch RecipeParserError.noRecipeFound {
            GrocyLogger.warning("No recipe found on \(url.absoluteString).")
            loadErrorMessage = String(localized: "No recipe was found on this website. Only websites that provide schema.org recipe data are supported.")
        } catch {
            GrocyLogger.error("Loading recipe from \(url.absoluteString) failed. \(error)")
            loadErrorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Translation

    /// Translates the ingredient names when the recipe is in another language than the products and the languages are installed.
    /// Otherwise, when the languages can be downloaded, offers the translation.
    private func translateIngredients() async {
        guard var translatedDraft = draft, let languages = RecipeImportTranslation.languages(of: translatedDraft, mapper: mapper),
            !RecipeImportTranslation.ingredientsToTranslate(in: translatedDraft).isEmpty
        else { return }
        switch await RecipeImportTranslation.status(from: languages.source, to: languages.target) {
        case .installed:
            isTranslating = true
            if await RecipeImportTranslation.translateIfInstalled(&translatedDraft, mapper: mapper), draft?.sourceURL == translatedDraft.sourceURL {
                draft = translatedDraft
            }
            isTranslating = false
        case .supported:
            translationOffer = languages
        default:
            break
        }
    }

    /// Translates with a session from `translationTask`, after the person downloaded the languages.
    private func translate(with session: TranslationSession) async {
        guard var translatedDraft = draft else { return }
        stopIntelligenceMatching()
        isTranslating = true
        do {
            try await RecipeImportTranslation.translate(&translatedDraft, with: session, mapper: mapper)
            if draft?.sourceURL == translatedDraft.sourceURL {
                draft = translatedDraft
            }
            translationOffer = nil
        } catch {
            GrocyLogger.warning("Translating the ingredients failed. \(error)")
        }
        isTranslating = false
        translationConfiguration = nil
        startIntelligenceMatching()
    }

    private func languageName(_ language: Locale.Language) -> String {
        language.languageCode.flatMap { locale.localizedString(forLanguageCode: $0.identifier) } ?? language.minimalIdentifier
    }

    // MARK: - Apple Intelligence

    private func startIntelligenceMatching() {
        intelligenceTask?.cancel()
        guard useAppleIntelligence, AppleIntelligenceStatus.isAppleIntelligenceAvailable else { return }
        intelligenceTask = Task { await matchWithAppleIntelligence() }
    }

    private func stopIntelligenceMatching() {
        intelligenceTask?.cancel()
        intelligenceTask = nil
        intelligenceProgress = nil
    }

    /// Asks Apple Intelligence for the products of ingredients whose names match none, e.g. "Pflanzenöl" → "Rapsöl".
    /// One ingredient at a time, as the model answers one request at a time. Results are suggestions the person checks.
    private func matchWithAppleIntelligence() async {
        guard let ingredientIDs = draft?.ingredients.filter(RecipeImportMapper.needsIntelligenceMatch).map(\.id), !ingredientIDs.isEmpty else { return }
        let matcher = AICategoryMatcher()
        intelligenceProgress = RecipeImportIntelligenceProgress(total: ingredientIDs.count)
        var suggestedCount = 0

        for id in ingredientIDs {
            guard !Task.isCancelled else { break }
            // The person may have chosen a product in the meantime
            if let ingredient = draft?.ingredients.first(where: { $0.id == id }), RecipeImportMapper.needsIntelligenceMatch(ingredient) {
                intelligenceProgress?.currentIngredientID = id
                let candidates = mapper.intelligenceCandidates(for: ingredient.productName)
                do {
                    // Offering "none" lets the model decline, instead of picking the closest product when none fits
                    let result = try await matcher.matchByNames(word: ingredient.productName, categoryNames: candidates.map(\.name) + [Self.noMatchingProduct])
                    try Task.checkCancellation()
                    GrocyLogger.info("Apple Intelligence matched \(ingredient.line.name) to \(result.categoryName) with confidence \(result.confidence).")
                    if result.confidence >= Self.minimumIntelligenceConfidence,
                        let product = candidates.first(where: { $0.name.localizedCaseInsensitiveCompare(result.categoryName) == .orderedSame })
                    {
                        // Only very confident matches are used: the model is asked again whether the product really is the ingredient
                        let isConfirmed = try await matcher.confirmMatch(word: ingredient.productName, categoryName: product.name)
                        try Task.checkCancellation()
                        GrocyLogger.info("Apple Intelligence \(isConfirmed ? "confirmed" : "rejected") \(product.name) for \(ingredient.line.name).")
                        if isConfirmed,
                            let index = draft?.ingredients.firstIndex(where: { $0.id == id }),
                            var current = draft?.ingredients[index],
                            RecipeImportMapper.needsIntelligenceMatch(current)
                        {
                            mapper.intelligenceSuggested(product, for: &current)
                            draft?.ingredients[index] = current
                            suggestedCount += 1
                        }
                    }
                } catch is CancellationError {
                    break
                } catch {
                    GrocyLogger.warning("Matching \(ingredient.line.name) with Apple Intelligence failed. \(error)")
                }
            }
            intelligenceProgress?.completed += 1
        }

        if !Task.isCancelled {
            GrocyLogger.info("Apple Intelligence suggested products for \(suggestedCount) of \(ingredientIDs.count) ingredients.")
            intelligenceProgress = nil
            intelligenceTask = nil
        }
    }

    /// Answers of the model below this confidence are left out, so the person chooses the product.
    private static let minimumIntelligenceConfidence = 0.9
    /// The answer for "no product fits". It's in English like the model's instructions; it's never shown.
    private static let noMatchingProduct = "None of these products"

    // MARK: - Saving

    private func saveRecipe() async {
        // Suggestions arriving while saving would change ingredients that are being saved
        stopIntelligenceMatching()
        guard let draft else { return }
        isProcessing = true
        isSuccessful = nil
        errorMessage = nil

        do {
            let recipeID: Int
            if let createdRecipeID {
                recipeID = createdRecipeID
            } else {
                var pictureFileName: String? = nil
                if draft.importPicture, let imageURL = draft.imageURL {
                    pictureFileName = await uploadPicture(from: imageURL, recipeName: draft.name)
                }
                let recipe = Recipe(
                    id: try grocyVM.findNextID(.recipes),
                    name: draft.name,
                    recipeDescription: draft.preparationHTML,
                    pictureFileName: pictureFileName,
                    baseServings: draft.baseServings,
                    desiredServings: draft.baseServings
                )
                let creation = try await grocyVM.postMDObject(object: .recipes, content: recipe)
                recipeID = creation.createdObjectID
                createdRecipeID = recipeID
                GrocyLogger.info("Importing recipe \(draft.name) was successful.")
            }

            var failedIngredients: [ImportedIngredient] = []
            var usedIDs = Set(grocyVM.recipesPos.map(\.id))
            for ingredient in draft.ingredientsToSave {
                guard let recipePos = recipePos(for: ingredient, recipeID: recipeID, usedIDs: &usedIDs) else { continue }
                do {
                    _ = try await grocyVM.postMDObject(object: .recipes_pos, content: recipePos)
                    GrocyLogger.info("Adding ingredient \(ingredient.line.originalText) was successful.")
                    // Saved ingredients are not posted again when the person tries again
                    self.draft?.markSaved(ingredient)
                } catch {
                    GrocyLogger.error("Adding ingredient \(ingredient.line.originalText) failed. \(error)")
                    failedIngredients.append(ingredient)
                }
            }

            await grocyVM.requestData(objects: [.recipes, .recipes_pos])
            RecipeImportProductAliases.remember(self.draft?.ingredients.filter(\.isSaved) ?? [], products: mdProducts)

            if failedIngredients.isEmpty {
                isSuccessful = true
            } else {
                isSuccessful = false
                let names = failedIngredients.map(\.line.originalText).joined(separator: ", ")
                errorMessage = String(localized: "The recipe was saved, but these ingredients couldn't be added: \(names)")
            }
        } catch {
            GrocyLogger.error("Importing recipe \(draft.name) failed. \(error)")
            isSuccessful = false
            if let apiError = error as? APIError {
                errorMessage = apiError.displayMessage
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isProcessing = false
    }

    /// The Grocy ingredient for an imported one, with the next free ID.
    private func recipePos(for ingredient: ImportedIngredient, recipeID: Int, usedIDs: inout Set<Int>) -> RecipePos? {
        var id = 1
        while usedIDs.contains(id) { id += 1 }
        guard let recipePos = mapper.recipePos(for: ingredient, id: id, recipeID: recipeID) else { return nil }
        usedIDs.insert(id)
        return recipePos
    }

    /// Downloads the recipe's picture and uploads it to Grocy. Returns the file name, or `nil` when it failed.
    /// The recipe is still imported without a picture then.
    private func uploadPicture(from url: URL, recipeName: String) async -> String? {
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let jpegData = Self.jpegData(from: data) else {
                GrocyLogger.warning("The recipe picture from \(url.absoluteString) couldn't be converted.")
                return nil
            }
            let fileName = "\(UUID())_\(recipeName.cleanedFileName).jpg"
            guard let fileNameData = fileName.data(using: .utf8) else { return nil }
            try await grocyVM.uploadFileData(fileData: jpegData, groupName: PictureType.recipePictures.rawValue, fileName: fileNameData.base64EncodedString())
            GrocyLogger.info("Uploading recipe picture was successful.")
            return fileName
        } catch {
            GrocyLogger.warning("Uploading recipe picture failed. \(error)")
            return nil
        }
    }

    /// Converts a picture in any format (e.g. WebP) to a JPEG of at most 2000 pixels.
    nonisolated private static func jpegData(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2000,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    // MARK: - Body

    /// An ingredient's form, which edits the draft directly: pushed on iPhone and iPad, in a sheet on the Mac.
    @ViewBuilder
    private func interactionForm(_ interaction: RecipeImportInteraction) -> some View {
        switch interaction {
        case .editIngredient(let id):
            if let ingredient = draft?.ingredients.first(where: { $0.id == id }) {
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
            isMatching: intelligenceProgress?.currentIngredientID == ingredient.id,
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
            if isSuccessful == false, let errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }

            urlSection

            if isLoading {
                Section {
                    ProgressView("Loading recipe…")
                        .frame(maxWidth: .infinity)
                }
            } else if let draft {
                if isTranslating {
                    Section {
                        ProgressView("Translating ingredients…")
                            .frame(maxWidth: .infinity)
                    }
                } else if let translationOffer {
                    Section {
                        Button(
                            action: {
                                translationConfiguration = TranslationSession.Configuration(source: translationOffer.source, target: translationOffer.target)
                            },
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
                if let intelligenceProgress {
                    RecipeImportIntelligenceProgressView(progress: intelligenceProgress, onStop: stopIntelligenceMatching)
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
            await updateData()
        }
        .translationTask(translationConfiguration) { session in
            await translate(with: session)
        }
        // A product or unit created for one ingredient may fit others too ("Bund" for parsley and chives)
        .onChange(of: mdProducts.map(\.id)) {
            fillMissingMatches()
        }
        .onChange(of: mdQuantityUnits.map(\.id)) {
            fillMissingMatches()
        }
        // Connected units can be converted now, so Grocy can check the amounts in stock
        .onChange(of: mdQuantityUnitConversions.map(\.id)) {
            refreshConversions()
        }
        .sheet(
            isPresented: Binding(get: { unitConnections != nil }, set: { if !$0 { unitConnections = nil } }),
            content: {
                if let unitConnections {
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
                            await saveRecipe()
                        }
                    },
                    label: {
                        // While it runs, the icon becomes an animated progress symbol. It stays an image: with a ProgressView as its icon,
                        // the item loses its icon and leaves iPhone Duo's vertical bar for a text-only button at the bottom.
                        Label("Save", systemImage: isProcessing ? MySymbols.progress : MySymbols.save)
                            .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                    }
                )
                .disabled(draft == nil || !(isNameCorrect || createdRecipeID != nil) || (draft?.baseServings ?? 0) <= 0 || isProcessing || isLoading)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: isSuccessful) {
            if isSuccessful == true {
                finishForm()
            }
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }

    /// A binding to the draft that never force-unwraps it. While a new recipe loads, the draft is `nil`,
    /// but the views of the old one may still read it once while they go away; they get the old draft then.
    private func draftBinding(fallback: RecipeImportDraft) -> Binding<RecipeImportDraft> {
        Binding(
            get: { draft ?? fallback },
            set: { newValue in
                if draft != nil {
                    draft = newValue
                }
            }
        )
    }

    /// A binding to one ingredient, found by its ID rather than its index, which changes when another recipe is loaded.
    private func ingredientBinding(id: UUID, fallback: ImportedIngredient) -> Binding<ImportedIngredient> {
        Binding(
            get: { draft?.ingredients.first(where: { $0.id == id }) ?? fallback },
            set: { newValue in
                if let index = draft?.ingredients.firstIndex(where: { $0.id == id }) {
                    draft?.ingredients[index] = newValue
                }
            }
        )
    }

    private func refreshConversions() {
        guard var updatedDraft = draft else { return }
        mapper.refreshConversions(in: &updatedDraft)
        draft = updatedDraft
    }

    private func fillMissingMatches() {
        guard var updatedDraft = draft else { return }
        mapper.fillMissingMatches(in: &updatedDraft)
        draft = updatedDraft
    }

    // MARK: - Sections

    private var urlSection: some View {
        Section {
            TextField(
                text: $urlText,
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
            .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading || isProcessing)
        } footer: {
            if let loadErrorMessage {
                Label {
                    Text(loadErrorMessage)
                } icon: {
                    Image(systemName: MySymbols.warning)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                }
            } else if draft == nil {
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
            .onChange(of: draft.wrappedValue.name) {
                isNameCorrect = checkNameCorrect()
            }
            .disabled(createdRecipeID != nil)

            MyDoubleStepper(
                amount: draft.baseServings,
                description: "Servings",
                descriptionInfo: "The ingredients listed here result in this amount of servings",
                minAmount: 0.0000001,
                systemImage: MySymbols.amount
            )
            .disabled(createdRecipeID != nil)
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
                    .disabled(createdRecipeID != nil)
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
                        unitConnections = connections
                    },
                    label: {
                        Label("Connect units", systemImage: MySymbols.connectUnit)
                    }
                )
                .disabled(isProcessing || createdRecipeID != nil && draft.wrappedValue.ingredientsToSave.isEmpty)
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

// MARK: - Saved ingredients

extension RecipeImportDraft {
    mutating func markSaved(_ ingredient: ImportedIngredient) {
        guard let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) else { return }
        ingredients[index].isSaved = true
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        RecipeImportView(url: "https://www.chefkoch.de/rezepte/3349111497722186/Weisser-Spargel-mit-Butter-und-Parmesan.html")
    }
}
