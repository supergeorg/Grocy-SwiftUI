//
//  MDProductMergeView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.11.26.
//

import SwiftData
import SwiftUI

/// Merges two products, like Grocy web's products list: the stock, journal, barcodes, quantity unit conversions,
/// recipe ingredients, meal plan entries and shopping list items of the product to remove go to the product to keep,
/// then the product to remove is deleted.
struct MDProductMergeView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \MDProduct.name, order: .forward) private var mdProducts: MDProducts

    @State private var productToKeepID: Int?
    @State private var productToRemoveID: Int?
    @State private var showConfirmation = false
    @State private var isProcessing = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil

    init(productToKeepID: Int? = nil) {
        _productToKeepID = State(initialValue: productToKeepID)
    }

    private var productToKeep: MDProduct? {
        mdProducts.first(where: { $0.id == productToKeepID })
    }

    private var productToRemove: MDProduct? {
        mdProducts.first(where: { $0.id == productToRemoveID })
    }

    private var isValid: Bool {
        productToKeep != nil && productToRemove != nil && productToKeepID != productToRemoveID
    }

    private func merge() async {
        guard let keepID = productToKeepID, let removeID = productToRemoveID else { return }
        isProcessing = true
        isSuccessful = nil
        do {
            try await grocyVM.mergeProducts(keepID: keepID, removeID: removeID)
            GrocyLogger.info("Merging product \(removeID) into \(keepID) was successful.")
            await grocyVM.requestData(
                objects: [.products, .product_barcodes, .quantity_unit_conversions, .shopping_list, .stock, .recipes_pos, .meal_plan],
                additionalObjects: [.stock, .volatileStock]
            )
            isSuccessful = true
        } catch {
            GrocyLogger.error("Merging product \(removeID) into \(keepID) failed. \(error)")
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
            isSuccessful = false
        }
        isProcessing = false
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }
            Section {
                ProductField(productID: $productToKeepID, description: "Product to keep", descriptionInfo: "After merging, this product will be kept")
                ProductField(
                    productID: $productToRemoveID,
                    description: "Product to remove",
                    descriptionInfo:
                        "After merging, all occurences of this product will be replaced by the kept product (means this product will not exist anymore)"
                )
            } footer: {
                if productToKeepID != nil, productToKeepID == productToRemoveID {
                    Text("Choose two different products")
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Merge products")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    showConfirmation = true
                } label: {
                    Label("Merge", systemImage: isProcessing ? MySymbols.progress : MySymbols.merge)
                        .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                }
                .disabled(!isValid || isProcessing)
                .keyboardShortcut(.defaultAction)
            }
        }
        .alert(
            "Merge \"\(productToRemove?.name ?? "")\" into \"\(productToKeep?.name ?? "")\"?",
            isPresented: $showConfirmation
        ) {
            Button("Cancel", role: .cancel) {}
            // No destructive role: the person chose to merge, this button carries out their intent (HIG).
            Button("Merge") {
                Task { await merge() }
            }
        } message: {
            Text("\"\(productToRemove?.name ?? "")\" will be deleted. This can't be undone.")
        }
        .onChange(of: isSuccessful) {
            if isSuccessful == true {
                dismiss()
            }
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDProductMergeView(productToKeepID: 1)
    }
}
