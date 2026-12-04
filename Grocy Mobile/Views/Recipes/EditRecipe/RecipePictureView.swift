//
//  RecipePictureView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 05.02.26.
//

import PhotosUI
import SwiftUI

struct RecipePictureView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @State private var showCamera = false
    #if os(iOS)
        @State private var capturedImage: UIImage?
    #endif

    var existingRecipe: Recipe

    @Binding var pictureFileName: String?

    @State private var isProcessing: Bool = false

    @State private var recipeImageFilename: String?
    @State private var recipeImageItem: PhotosPickerItem?
    @State private var recipeImageData: Data?
    @State private var recipeImage: Image?

    private func deletePicture() async {
        isProcessing = true
        do {
            try await RecipePictureStore.delete(of: existingRecipe, grocyVM: grocyVM)
            pictureFileName = nil
        } catch {
            GrocyLogger.error("Deleting the recipe picture failed. \(error)")
            reportActionFailure("Couldn't change the picture", error)
        }
        isProcessing = false
    }

    /// The same upload as the products': an upright JPEG, saved in the recipe, replacing the old picture.
    private func uploadPicture() async {
        guard let recipeImageData else { return }
        isProcessing = true
        do {
            pictureFileName = try await RecipePictureStore.upload(recipeImageData, for: existingRecipe, grocyVM: grocyVM)
            recipeImageFilename = nil
            recipeImage = nil
            recipeImageItem = nil
            self.recipeImageData = nil
        } catch {
            GrocyLogger.error("Uploading the recipe picture failed. \(error)")
            reportActionFailure("Couldn't change the picture", error)
        }
        isProcessing = false
    }

    var body: some View {
        List {
            if let pictureFileName = pictureFileName, !pictureFileName.isEmpty {
                Section {
                    VStack(alignment: .leading) {
                        PictureView(
                            pictureFileName: pictureFileName,
                            pictureType: .recipePictures,
                            maxPointSize: Sizes.pictureLargeMaxSize,
                            accessibilityLabel: "Recipe picture"
                        )
                        .clipShape(.rect(cornerRadius: 5.0))
                        .frame(maxWidth: Sizes.picturePreview, maxHeight: Sizes.picturePreview)
                        Text(pictureFileName)
                            .font(.caption)
                    }
                    // The destructive role colors the button, instead of a hard-coded red label.
                    Button(
                        role: .destructive,
                        action: {
                            Task {
                                await deletePicture()
                            }
                        },
                        label: {
                            Label("Delete", systemImage: MySymbols.delete)
                        }
                    )
                    .disabled(isProcessing)
                }
            }
            Section {
                PhotosPicker(
                    selection: $recipeImageItem,
                    matching: .images,
                    label: {
                        Label("Select picture from gallery", systemImage: MySymbols.gallery)
                    }
                )
                #if os(iOS)
                    Button(
                        action: {
                            showCamera.toggle()
                        },
                        label: {
                            Label("Add picture from camera", systemImage: MySymbols.camera)
                        }
                    )
                    .fullScreenCover(isPresented: $showCamera) {
                        CameraPicker(sourceType: .camera) { image in
                            capturedImage = image
                        }
                    }
                #endif
                if let recipeImage {
                    recipeImage
                        .resizable()
                        .scaledToFit()
                        // At most the preview size: a fixed size overflows narrow rows and large text sizes.
                        .frame(maxWidth: Sizes.picturePreview, maxHeight: Sizes.picturePreview)
                        .accessibilityLabel(Text("Selected picture"))
                    if let recipeImageFilename {
                        Text(recipeImageFilename)
                            .font(.caption)
                        Button(
                            action: {
                                Task {
                                    await uploadPicture()
                                }
                            },
                            label: {
                                Label("Upload picture", systemImage: MySymbols.upload)
                            }
                        )
                        .disabled(isProcessing)
                    }
                }
            }
        }
        #if os(iOS)
            .onChange(of: capturedImage) {
                Task {
                    if let uiImage = capturedImage {
                        // Convert UIImage to JPEG data
                        if let data = uiImage.jpegData(compressionQuality: 0.8) {
                            recipeImageFilename = "\(UUID())_\(existingRecipe.name.cleanedFileName).jpg"
                            recipeImageData = data

                            #if os(iOS)
                                recipeImage = Image(uiImage: uiImage)
                            #elseif os(macOS)
                                if let nsImage = NSImage(data: data) {
                                    recipeImage = Image(nsImage: nsImage)
                                }
                            #endif
                        }
                    }
                }
            }
        #endif
        .onChange(of: recipeImageItem) {
            Task {
                if let data = try? await recipeImageItem?.loadTransferable(type: Data.self) {
                    recipeImageFilename = "\(UUID())_\(existingRecipe.name.cleanedFileName).jpg"
                    recipeImageData = data
                    #if os(iOS)
                        if let uiImage = UIImage(data: data) {
                            recipeImage = Image(uiImage: uiImage)
                            return
                        }
                    #elseif os(macOS)
                        if let nsImage = NSImage(data: data) {
                            recipeImage = Image(nsImage: nsImage)
                            return
                        }
                    #endif
                }
            }
        }
    }
}

#Preview {
    @Previewable @State var pictureFileName: String? = nil
    NavigationStack {
        RecipePictureView(
            existingRecipe: Recipe(),
            pictureFileName: $pictureFileName
        )
    }
}
