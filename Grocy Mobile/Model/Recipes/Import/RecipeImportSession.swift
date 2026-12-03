//
//  RecipeImportSession.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import ImageIO
import Observation
import Translation
import UniformTypeIdentifiers

/// One recipe import: loading the website, translating and matching the ingredients, and saving the recipe.
/// `RecipeImportView` shows it and passes in the products and units it maps the ingredients with.
@Observable
final class RecipeImportSession {
    var urlText: String
    private(set) var isLoading: Bool = false
    var loadErrorMessage: String? = nil
    var draft: RecipeImportDraft? = nil
    /// The running load. A new load cancels it, so two loads never fill the draft at the same time.
    private var loadTask: Task<Void, Never>? = nil
    /// Apple Intelligence looking for products of ingredients that matched none by name.
    private var intelligenceTask: Task<Void, Never>? = nil
    private(set) var intelligenceProgress: RecipeImportIntelligenceProgress? = nil
    /// The recipe's and the household's language, when the ingredient names can be translated after downloading the languages.
    private(set) var translationOffer: (source: Locale.Language, target: Locale.Language)? = nil
    /// Set to translate with `translationTask`, which asks the person to download the languages.
    var translationConfiguration: TranslationSession.Configuration? = nil
    private(set) var isTranslating: Bool = false

    private(set) var isProcessing: Bool = false
    private(set) var isSuccessful: Bool? = nil
    private(set) var errorMessage: String? = nil
    /// Set once the recipe exists on the server, so a failed ingredient doesn't lead to a second recipe.
    private(set) var createdRecipeID: Int? = nil
    /// The units to connect in "Connect units", or `nil` while it isn't shown.
    var unitConnections: [RecipeImportUnitConnection]? = nil
    /// The products the person chose for ingredients of earlier imports.
    private(set) var productAliases = RecipeImportProductAliases.load()

    init(url: String = "") {
        urlText = url
    }

    // Locations and product groups are suggested for products created from an ingredient
    private static let dataToUpdate: [ObjectEntities] = [
        .products, .quantity_units, .quantity_unit_conversions, .recipes, .recipes_pos, .locations, .product_groups,
    ]
    func updateData(grocyVM: GrocyViewModel) async {
        await grocyVM.requestData(objects: Self.dataToUpdate)
    }

    /// Stops the running load and matching, when the form closes.
    func cancel() {
        loadTask?.cancel()
        stopIntelligenceMatching()
    }

    var canSave: Bool {
        guard let draft else { return false }
        return draft.baseServings > 0 && !isProcessing && !isLoading
    }

    // MARK: - Loading

    var websiteURL: URL? {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), url.scheme == "https" || url.scheme == "http", url.host() != nil else { return nil }
        return url
    }

    /// Starts loading the recipe, unless a load is already running (e.g. "Load recipe" pressed twice).
    /// `mapper` is called once the products are loaded, so it maps with the current ones.
    func startLoading(grocyVM: GrocyViewModel, useAppleIntelligence: Bool, mapper: @escaping @MainActor () -> RecipeImportMapper) {
        guard !isLoading, !isProcessing else { return }
        guard let url = websiteURL else {
            loadErrorMessage = String(localized: "Enter a website address that starts with http:// or https://.")
            return
        }
        // Set before the task starts: taps arriving before it runs then find a load in progress
        isLoading = true
        stopIntelligenceMatching()
        loadTask?.cancel()
        loadTask = Task { await loadRecipe(from: url, grocyVM: grocyVM, useAppleIntelligence: useAppleIntelligence, mapper: mapper) }
    }

    private func loadRecipe(from url: URL, grocyVM: GrocyViewModel, useAppleIntelligence: Bool, mapper makeMapper: @MainActor () -> RecipeImportMapper) async {
        isLoading = true
        loadErrorMessage = nil
        draft = nil
        translationOffer = nil
        translationConfiguration = nil
        createdRecipeID = nil
        isSuccessful = nil
        do {
            // Products and units are needed to map the ingredients
            await updateData(grocyVM: grocyVM)
            let parsedRecipes = try await RecipeParser.fetch(from: url)
            try Task.checkCancellation()
            guard let parsedRecipe = parsedRecipes.first else { throw RecipeParserError.noRecipeFound }
            let mapper = makeMapper()
            var newDraft = mapper.draft(from: parsedRecipe)
            if newDraft.sourceURL == nil {
                newDraft.sourceURL = url
                newDraft.preparationHTML = RecipePreparationFormat.html(introduction: parsedRecipe.schemaDescription, steps: newDraft.steps, sourceURL: url)
            }
            draft = newDraft
            GrocyLogger.info("Loading recipe from \(url.host() ?? "website") was successful.")
            await translateIngredients(mapper: mapper)
            try Task.checkCancellation()
            startIntelligenceMatching(useAppleIntelligence: useAppleIntelligence, mapper: mapper)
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
    private func translateIngredients(mapper: RecipeImportMapper) async {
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

    /// Asks for the languages to be downloaded; `translationTask` then calls `translate(with:)`.
    func acceptTranslationOffer() {
        guard let translationOffer else { return }
        translationConfiguration = TranslationSession.Configuration(source: translationOffer.source, target: translationOffer.target)
    }

    /// Translates with a session from `translationTask`, after the person downloaded the languages.
    func translate(with session: TranslationSession, useAppleIntelligence: Bool, mapper: RecipeImportMapper) async {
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
        startIntelligenceMatching(useAppleIntelligence: useAppleIntelligence, mapper: mapper)
    }

    // MARK: - Apple Intelligence

    private func startIntelligenceMatching(useAppleIntelligence: Bool, mapper: RecipeImportMapper) {
        intelligenceTask?.cancel()
        guard useAppleIntelligence, AppleIntelligenceStatus.isAppleIntelligenceAvailable else { return }
        intelligenceTask = Task { await matchWithAppleIntelligence(mapper: mapper) }
    }

    func stopIntelligenceMatching() {
        intelligenceTask?.cancel()
        intelligenceTask = nil
        intelligenceProgress = nil
    }

    /// Asks Apple Intelligence for the products of ingredients whose names match none, e.g. "Pflanzenöl" → "Rapsöl".
    /// One ingredient at a time, as the model answers one request at a time. Results are suggestions the person checks.
    private func matchWithAppleIntelligence(mapper: RecipeImportMapper) async {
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

    // MARK: - Editing

    /// Matches products and units created meanwhile, e.g. a "Bund" created for parsley fits chives too.
    func fillMissingMatches(mapper: RecipeImportMapper) {
        guard var updatedDraft = draft else { return }
        mapper.fillMissingMatches(in: &updatedDraft)
        draft = updatedDraft
    }

    /// Updates the conversions after units were connected, so Grocy can check the amounts in stock.
    func refreshConversions(mapper: RecipeImportMapper) {
        guard var updatedDraft = draft else { return }
        mapper.refreshConversions(in: &updatedDraft)
        draft = updatedDraft
    }

    // MARK: - Saving

    func saveRecipe(grocyVM: GrocyViewModel, mapper: RecipeImportMapper) async {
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
                    pictureFileName = await uploadPicture(from: imageURL, recipeName: draft.name, grocyVM: grocyVM)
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
                guard let recipePos = Self.recipePos(for: ingredient, recipeID: recipeID, usedIDs: &usedIDs, mapper: mapper) else { continue }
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
            RecipeImportProductAliases.remember(self.draft?.ingredients.filter(\.isSaved) ?? [], products: mapper.products)
            productAliases = RecipeImportProductAliases.load()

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
    private static func recipePos(for ingredient: ImportedIngredient, recipeID: Int, usedIDs: inout Set<Int>, mapper: RecipeImportMapper) -> RecipePos? {
        var id = 1
        while usedIDs.contains(id) { id += 1 }
        guard let recipePos = mapper.recipePos(for: ingredient, id: id, recipeID: recipeID) else { return nil }
        usedIDs.insert(id)
        return recipePos
    }

    /// Downloads the recipe's picture and uploads it to Grocy. Returns the file name, or `nil` when it failed.
    /// The recipe is still imported without a picture then.
    private func uploadPicture(from url: URL, recipeName: String, grocyVM: GrocyViewModel) async -> String? {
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
}

// MARK: - Saved ingredients

extension RecipeImportDraft {
    mutating func markSaved(_ ingredient: ImportedIngredient) {
        guard let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) else { return }
        ingredients[index].isSaved = true
    }
}
