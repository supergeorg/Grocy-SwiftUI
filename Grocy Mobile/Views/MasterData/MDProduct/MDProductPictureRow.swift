//
//  MDProductPictureRow.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Saves product pictures in Grocy's file group `productpictures` and in the product.
enum ProductPictureStore {
    /// Uploads a picture as an upright JPEG, saves it in the product and deletes the picture it replaces. Returns the
    /// new file name.
    static func upload(_ data: Data, for product: MDProduct, grocyVM: GrocyViewModel) async throws -> String {
        guard let jpegData = uprightJPEG(from: data) else {
            throw APIError.invalidResponse
        }
        let fileName = "\(UUID().uuidString)_\(product.name.cleanedFileName).jpg"
        try await grocyVM.uploadFileData(fileData: jpegData, groupName: "productpictures", fileName: encoded(fileName))
        let replacedFileName = product.pictureFileName
        try await save(fileName, in: product, grocyVM: grocyVM)
        if let replacedFileName, !replacedFileName.isEmpty {
            try? await grocyVM.deleteFile(groupName: "productpictures", fileName: encoded(replacedFileName))
        }
        GrocyLogger.info("Uploading the product picture was successful.")
        return fileName
    }

    /// Deletes the product's picture.
    static func delete(of product: MDProduct, grocyVM: GrocyViewModel) async throws {
        if let fileName = product.pictureFileName, !fileName.isEmpty {
            try await grocyVM.deleteFile(groupName: "productpictures", fileName: encoded(fileName))
        }
        try await save(nil, in: product, grocyVM: grocyVM)
        GrocyLogger.info("Deleting the product picture was successful.")
    }

    private static func save(_ fileName: String?, in product: MDProduct, grocyVM: GrocyViewModel) async throws {
        product.pictureFileName = fileName
        try await grocyVM.putMDObjectWithID(object: .products, id: product.id, content: product)
        await grocyVM.requestData(objects: [.products])
    }

    /// Grocy's files API takes the file name base64-encoded.
    private static func encoded(_ fileName: String) -> String {
        Data(fileName.utf8).base64EncodedString()
    }
}

#if os(macOS)
    /// The product picture as a row of the Mac's product form: a thumbnail and a menu to choose a picture file (or a
    /// photo) or delete it. An image file can also be dropped on the row. A chosen picture is saved right away, like on
    /// the picture page of iPhone and iPad.
    struct MDProductPictureRow: View {
        @Environment(GrocyViewModel.self) private var grocyVM

        /// Nil while the product isn't on the server: a picture needs the product's ID.
        var existingProduct: MDProduct?
        @Binding var pictureFileName: String?

        @State private var showFileImporter = false
        @State private var showPhotoPicker = false
        @State private var pickedPhoto: PhotosPickerItem?
        @State private var isProcessing = false
        @State private var isDropTargeted = false
        @State private var errorMessage: String?

        private var hasPicture: Bool {
            !(pictureFileName ?? "").isEmpty
        }

        var body: some View {
            LabeledContent {
                HStack(spacing: Spacing.medium) {
                    thumbnail
                    Menu("Edit") {
                        Button("Select file", systemImage: MySymbols.userfieldFile) {
                            showFileImporter = true
                        }
                        Button("Select product picture from gallery", systemImage: MySymbols.gallery) {
                            showPhotoPicker = true
                        }
                        if hasPicture {
                            Divider()
                            Button("Delete product picture", systemImage: MySymbols.delete, role: .destructive) {
                                Task { await deletePicture() }
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(existingProduct == nil || isProcessing)
                }
            } label: {
                MyLabelWithSubtitle(
                    title: "Product picture",
                    subTitle: existingProduct == nil ? "Product is not on server" : (hasPicture ? nil : "No product picture"),
                    systemImage: MySymbols.picture
                )
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url):
                    Task { await upload(contentsOf: url) }
                case .failure(let error):
                    GrocyLogger.error("Choosing a product picture failed. \(error)")
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) {
                guard let pickedPhoto else { return }
                Task {
                    if let data = try? await pickedPhoto.loadTransferable(type: Data.self) {
                        await upload(data)
                    }
                    self.pickedPhoto = nil
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard existingProduct != nil, !isProcessing,
                    let url = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true })
                else { return false }
                Task { await upload(contentsOf: url) }
                return true
            } isTargeted: { isTargeted in
                isDropTargeted = isTargeted
            }
            .alert(
                "Couldn't save the product picture",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                actions: { Button("OK", role: .cancel) {} },
                message: { Text(errorMessage ?? "") }
            )
        }

        @ViewBuilder
        private var thumbnail: some View {
            Group {
                if isProcessing {
                    ProgressView()
                        .controlSize(.small)
                } else if let pictureFileName, hasPicture {
                    PictureView(pictureFileName: pictureFileName, pictureType: .productPictures)
                        // A new picture is loaded again.
                        .id(pictureFileName)
                        .clipShape(.rect(cornerRadius: Spacing.small))
                }
            }
            .frame(width: Sizes.productPictureThumbnail, height: Sizes.productPictureThumbnail)
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: Spacing.small)
                        .strokeBorder(Color.accentColor, lineWidth: Sizes.dropTargetLineWidth)
                }
            }
        }

        private func upload(contentsOf url: URL) async {
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if isAccessing { url.stopAccessingSecurityScopedResource() }
            }
            do {
                await upload(try Data(contentsOf: url))
            } catch {
                GrocyLogger.error("Reading the product picture failed. \(error)")
                errorMessage = error.localizedDescription
            }
        }

        private func upload(_ data: Data) async {
            guard let existingProduct else { return }
            isProcessing = true
            defer { isProcessing = false }
            do {
                pictureFileName = try await ProductPictureStore.upload(data, for: existingProduct, grocyVM: grocyVM)
            } catch {
                GrocyLogger.error("Uploading the product picture failed. \(error)")
                errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
            }
        }

        private func deletePicture() async {
            guard let existingProduct else { return }
            isProcessing = true
            defer { isProcessing = false }
            do {
                try await ProductPictureStore.delete(of: existingProduct, grocyVM: grocyVM)
                pictureFileName = nil
            } catch {
                GrocyLogger.error("Deleting the product picture failed. \(error)")
                errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
            }
        }
    }

    #Preview(traits: .previewData) {
        @Previewable @State var pictureFileName: String? = nil
        Form {
            MDProductPictureRow(existingProduct: MDProduct(name: "Product"), pictureFileName: $pictureFileName)
        }
        .formStyle(.grouped)
    }
#endif
