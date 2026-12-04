//
//  PictureStore.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation

/// The one way the app uploads and deletes pictures in Grocy's file groups (products, recipes): as upright JPEGs
/// (Grocy ignores the orientation tag), with a unique name so caches never show an old picture, and removing the
/// picture a new one replaces.
enum PictureStore {
    /// Uploads a picture as an upright JPEG into the file group, named after `name`.
    /// - Returns: The new file name.
    static func upload(_ data: Data, group: PictureType, namedAfter name: String, grocyVM: GrocyViewModel) async throws -> String {
        guard let jpegData = uprightJPEG(from: data) else {
            throw APIError.invalidResponse
        }
        let fileName = "\(UUID().uuidString)_\(name.cleanedFileName).jpg"
        try await grocyVM.uploadFileData(fileData: jpegData, groupName: group.rawValue, fileName: encoded(fileName))
        return fileName
    }

    /// Deletes a picture of the file group. Nothing happens for an empty name.
    static func delete(_ fileName: String?, group: PictureType, grocyVM: GrocyViewModel) async throws {
        guard let fileName, !fileName.isEmpty else { return }
        try await grocyVM.deleteFile(groupName: group.rawValue, fileName: encoded(fileName))
    }

    /// Uploads a picture, lets `save` store its name in the object, then deletes the picture it replaced (if that fails,
    /// only a file is left over).
    static func replace(
        _ replacedFileName: String?,
        with data: Data,
        group: PictureType,
        namedAfter name: String,
        grocyVM: GrocyViewModel,
        save: (String) async throws -> Void
    ) async throws -> String {
        let fileName = try await upload(data, group: group, namedAfter: name, grocyVM: grocyVM)
        do {
            try await save(fileName)
        } catch {
            // The object still points at its old picture, so the new file isn't needed.
            try? await delete(fileName, group: group, grocyVM: grocyVM)
            throw error
        }
        try? await delete(replacedFileName, group: group, grocyVM: grocyVM)
        return fileName
    }

    /// Grocy's files API takes the file name base64-encoded.
    static func encoded(_ fileName: String) -> String {
        Data(fileName.utf8).base64EncodedString()
    }
}

/// Saves product pictures in Grocy's file group `productpictures` and in the product.
enum ProductPictureStore {
    /// Uploads a picture as an upright JPEG, saves it in the product and deletes the picture it replaces.
    /// - Returns: The new file name.
    static func upload(_ data: Data, for product: MDProduct, grocyVM: GrocyViewModel) async throws -> String {
        let fileName = try await PictureStore.replace(
            product.pictureFileName,
            with: data,
            group: .productPictures,
            namedAfter: product.name,
            grocyVM: grocyVM
        ) { fileName in
            try await save(fileName, in: product, grocyVM: grocyVM)
        }
        GrocyLogger.info("Uploading the product picture was successful.")
        return fileName
    }

    /// Deletes the product's picture.
    static func delete(of product: MDProduct, grocyVM: GrocyViewModel) async throws {
        try await PictureStore.delete(product.pictureFileName, group: .productPictures, grocyVM: grocyVM)
        try await save(nil, in: product, grocyVM: grocyVM)
        GrocyLogger.info("Deleting the product picture was successful.")
    }

    private static func save(_ fileName: String?, in product: MDProduct, grocyVM: GrocyViewModel) async throws {
        product.pictureFileName = fileName
        try await grocyVM.putMDObjectWithID(object: .products, id: product.id, content: product)
        await grocyVM.requestData(objects: [.products])
    }
}

/// Saves recipe pictures in Grocy's file group `recipepictures` and in the recipe.
enum RecipePictureStore {
    /// Uploads a picture as an upright JPEG, saves it in the recipe and deletes the picture it replaces.
    /// - Returns: The new file name.
    static func upload(_ data: Data, for recipe: Recipe, grocyVM: GrocyViewModel) async throws -> String {
        let fileName = try await PictureStore.replace(
            recipe.pictureFileName,
            with: data,
            group: .recipePictures,
            namedAfter: recipe.name,
            grocyVM: grocyVM
        ) { fileName in
            try await save(fileName, in: recipe, grocyVM: grocyVM)
        }
        GrocyLogger.info("Uploading the recipe picture was successful.")
        return fileName
    }

    /// Deletes the recipe's picture.
    static func delete(of recipe: Recipe, grocyVM: GrocyViewModel) async throws {
        try await PictureStore.delete(recipe.pictureFileName, group: .recipePictures, grocyVM: grocyVM)
        try await save(nil, in: recipe, grocyVM: grocyVM)
        GrocyLogger.info("Deleting the recipe picture was successful.")
    }

    private static func save(_ fileName: String?, in recipe: Recipe, grocyVM: GrocyViewModel) async throws {
        recipe.pictureFileName = fileName
        try await grocyVM.putMDObjectWithID(object: .recipes, id: recipe.id, content: recipe)
        await grocyVM.requestData(objects: [.recipes])
    }
}
