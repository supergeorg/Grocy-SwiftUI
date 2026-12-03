//
//  MDProductPictureFormView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 08.03.21.
//

import PhotosUI
import SwiftUI

struct MDProductPictureFormView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM
    @State private var showCamera = false
    #if os(iOS)
        @State private var capturedImage: UIImage?
    #endif

    var existingProduct: MDProduct?

    @Binding var pictureFileName: String?

    @State private var isProcessing: Bool = false

    @State private var productImageFilename: String?
    @State private var productImageItem: PhotosPickerItem?
    @State private var productImageData: Data?
    @State private var productImage: Image?

    private func deletePicture() async {
        guard let product = existingProduct else { return }
        isProcessing = true
        do {
            try await ProductPictureStore.delete(of: product, grocyVM: grocyVM)
            pictureFileName = nil
        } catch {
            GrocyLogger.error("Deleting the product picture failed. \(error)")
            reportActionFailure("Couldn't change the picture", error)
        }
        isProcessing = false
    }

    /// The same upload as on the Mac: an upright JPEG, saved in the product, replacing the old picture.
    private func uploadPicture() async {
        guard let product = existingProduct, let productImageData else { return }
        isProcessing = true
        do {
            pictureFileName = try await ProductPictureStore.upload(productImageData, for: product, grocyVM: grocyVM)
            productImageFilename = nil
            productImage = nil
            productImageItem = nil
            self.productImageData = nil
        } catch {
            GrocyLogger.error("Uploading the product picture failed. \(error)")
            reportActionFailure("Couldn't change the picture", error)
        }
        isProcessing = false
    }

    var body: some View {
        Form {
            if let pictureFileName = pictureFileName, !pictureFileName.isEmpty {
                Section("Existing product picture") {
                    PictureView(
                        pictureFileName: pictureFileName,
                        pictureType: .productPictures,
                        maxPointSize: Sizes.pictureLargeMaxSize,
                        accessibilityLabel: "Product picture"
                    )
                    .clipShape(.rect(cornerRadius: Spacing.small))
                    .frame(maxWidth: Sizes.picturePreview, maxHeight: Sizes.picturePreview)
                    Text(pictureFileName)
                        .font(.caption)
                    Button("Delete product picture", systemImage: MySymbols.delete, role: .destructive) {
                        Task {
                            await deletePicture()
                        }
                    }
                    .disabled(isProcessing)
                }
            }
            Section {
                PhotosPicker(
                    selection: $productImageItem,
                    matching: .images,
                    label: {
                        Label("Select product picture from gallery", systemImage: MySymbols.gallery)
                    }
                )
                #if os(iOS)
                    Button(
                        action: {
                            showCamera.toggle()
                        },
                        label: {
                            Label("Add product picture from camera", systemImage: MySymbols.camera)
                        }
                    )
                    .fullScreenCover(isPresented: $showCamera) {
                        CameraPicker(sourceType: .camera) { image in
                            capturedImage = image
                        }
                    }
                #endif
                if let productImage {
                    productImage
                        .resizable()
                        .scaledToFit()
                        // At most the preview size: a fixed size overflows narrow rows and large text sizes.
                        .frame(maxWidth: Sizes.picturePreview, maxHeight: Sizes.picturePreview)
                        .accessibilityLabel(Text("Selected picture"))
                    if let productImageFilename = productImageFilename {
                        Text(productImageFilename)
                            .font(.caption)
                        Button(
                            action: {
                                Task {
                                    await uploadPicture()
                                }
                            },
                            label: {
                                Label("Upload product picture", systemImage: MySymbols.upload)
                            }
                        )
                        .disabled(isProcessing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Product picture")
        #if os(iOS)
            .onChange(of: capturedImage) {
                Task {
                    if let uiImage = capturedImage {
                        // Convert UIImage to JPEG data
                        if let data = uiImage.jpegData(compressionQuality: 0.8) {
                            if let product = existingProduct {
                                productImageFilename = "\(UUID())_\(product.name.cleanedFileName).jpg"
                            } else {
                                productImageFilename = "\(UUID()).jpg"
                            }
                            productImageData = data

                            #if os(iOS)
                                productImage = Image(uiImage: uiImage)
                            #elseif os(macOS)
                                if let nsImage = NSImage(data: data) {
                                    productImage = Image(nsImage: nsImage)
                                }
                            #endif
                        }
                    }
                }
            }
        #endif
        .onChange(of: productImageItem) {
            Task {
                if let data = try? await productImageItem?.loadTransferable(type: Data.self) {
                    if let product = existingProduct {
                        productImageFilename = "\(UUID())_\(product.name.cleanedFileName).jpg"
                    } else {
                        productImageFilename = "\(UUID()).jpg"
                    }
                    productImageData = data
                    #if os(iOS)
                        if let uiImage = UIImage(data: data) {
                            productImage = Image(uiImage: uiImage)
                            return
                        }
                    #elseif os(macOS)
                        if let nsImage = NSImage(data: data) {
                            productImage = Image(nsImage: nsImage)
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
        MDProductPictureFormView(
            pictureFileName: $pictureFileName
        )
    }
}
