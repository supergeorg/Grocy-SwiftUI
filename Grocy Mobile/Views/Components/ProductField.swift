//
//  ProductField.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 13.01.21.
//

import SwiftData
import SwiftUI

struct ProductField: View {
    #if os(iOS)
        struct SearchBar: UIViewRepresentable {
            // This is needed, since the .searchable modifier destroys the list layout.

            @Binding var text: String

            func makeUIView(context: UIViewRepresentableContext<SearchBar>) -> UISearchBar {
                let searchBar = UISearchBar(frame: .zero)
                searchBar.delegate = context.coordinator

                searchBar.placeholder = String(localized: "Search")
                searchBar.autocapitalizationType = .none
                searchBar.searchBarStyle = .minimal
                return searchBar
            }

            func updateUIView(_ uiView: UISearchBar, context: UIViewRepresentableContext<SearchBar>) {
                uiView.text = text
            }

            func makeCoordinator() -> SearchBar.Coordinator {
                return Coordinator(text: $text)
            }

            class Coordinator: NSObject, UISearchBarDelegate {

                @Binding var text: String

                init(text: Binding<String>) {
                    _text = text
                }

                func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
                    text = searchText
                }
            }
        }
    #endif

    @Environment(GrocyViewModel.self) private var grocyVM

    @Query(sort: \MDProduct.name, order: .forward) var mdProducts: MDProducts
    @Query(sort: \MDProductBarcode.id, order: .forward) var mdProductBarcodes: MDProductBarcodes

    @Binding var productID: Int?
    var description: LocalizedStringKey
    var descriptionInfo: LocalizedStringKey?
    var icon: String = MySymbols.product
    /// Hides products with "Disable own stock", like Grocy's web purchase, inventory and transfer pages (#230).
    var excludeNoOwnStock: Bool = false
    /// Set to a scanned product Grocycode, before the product is selected, so a form can use its stock entry.
    var scannedGrocyCode: Binding<GrocyCode?>? = nil
    /// Offers to create a product when a scanned barcode is unknown. The new product gets the barcode and is selected.
    var canCreateProduct: Bool = false

    @State private var searchTerm: String = ""
    #if os(iOS)
        @State private var isShowingScanner: Bool = false
        /// The last scanned code when no product has it as a barcode.
        @State private var unknownBarcode: String? = nil
    #endif

    private var filteredProducts: MDProducts {
        // The products with a barcode equal to the search term, found once instead of once for each product.
        let barcodeProductIDs: Set<Int> =
            searchTerm.isEmpty ? [] : Set(mdProductBarcodes.lazy.filter { $0.barcode == searchTerm }.map(\.productID))
        return
            mdProducts
            .filter {
                $0.active && !(excludeNoOwnStock && $0.noOwnStock)
                    && (searchTerm.isEmpty || barcodeProductIDs.contains($0.id) || $0.name.localizedCaseInsensitiveContains(searchTerm))
            }
            .sorted(by: {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            })
    }

    #if os(iOS)
        /// A product Grocycode selects its product. Any other code searches the names and barcodes.
        private func handleScan(_ result: CodeResult) {
            unknownBarcode = nil
            let grocyCode = GrocyCode(string: result.value)
            if let grocyCode, grocyCode.entityType == .product, filteredProducts.contains(where: { $0.id == grocyCode.entityID }) {
                searchTerm = ""
                scannedGrocyCode?.wrappedValue = grocyCode
                productID = grocyCode.entityID
            } else if let knownBarcode = mdProductBarcodes.first(matching: result) {
                searchTerm = knownBarcode.barcode
            } else {
                searchTerm = result.value
                // A Grocycode belongs to an existing object, so it never becomes a new product's barcode.
                unknownBarcode = grocyCode == nil ? result.value : nil
            }
        }

        var body: some View {
            pickerView
                .pickerStyle(.navigationLink)
        }
        var pickerView: some View {
            Picker(
                selection: $productID,
                label: HStack {
                    Label(description, systemImage: icon).foregroundStyle(.primary)
                    if let descriptionInfo {
                        FieldDescription(description: descriptionInfo)
                    }
                },
                content: {
                    HStack {
                        SearchBar(text: $searchTerm)
                        Button(
                            action: {
                                isShowingScanner.toggle()
                            },
                            label: {
                                Image(systemName: MySymbols.barcodeScan)
                            }
                        )
                        .accessibilityLabel(Text("Scan barcode"))
                        .macHelp("Scan barcode")
                        .sheet(isPresented: $isShowingScanner) {
                            CodeScannerSheetView { result in
                                handleScan(result)
                            }
                        }
                    }
                    // Only while the scanned code is what's searched for.
                    if canCreateProduct, let unknownBarcode, unknownBarcode == searchTerm {
                        CreateProductForBarcodeRow(barcode: unknownBarcode) { createdProductID in
                            productID = createdProductID
                            searchTerm = ""
                            self.unknownBarcode = nil
                        }
                    }
                    Text("").tag(nil as Int?)
                    ForEach(filteredProducts, id: \.id) { productElement in
                        Text(productElement.name).tag(productElement.id)
                    }
                }
            )
        }
    #elseif os(macOS)
        var body: some View {
            Picker(
                selection: $productID,
                label: Label(description, systemImage: MySymbols.product),
                content: {
                    Text("").tag(nil as Int?)
                    ForEach(filteredProducts, id: \.id) { productElement in
                        Text(productElement.name).tag(productElement.id)
                    }
                }
            )
            .frame(maxWidth: .infinity)
        }
    #endif
}

#if os(iOS)
    /// Creates a product with a scanned barcode from the product list, then goes back to the form.
    private struct CreateProductForBarcodeRow: View {
        /// Closes the pushed product list, which this row is part of.
        @Environment(\.dismiss) private var dismiss
        @Query private var userSettingsList: GrocyUserSettingsList

        var barcode: String
        var onCreated: (Int) -> Void

        @State private var showProductForm: Bool = false
        @State private var createdProductID: Int? = nil

        var body: some View {
            Button(
                action: {
                    showProductForm = true
                },
                label: {
                    Label {
                        Text("Create product")
                        Text(verbatim: barcode)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: MySymbols.new)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
            )
            // With the default style, the picker's row takes the tap and the button does nothing.
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            .sheet(
                isPresented: $showProductForm,
                onDismiss: {
                    // Not before the sheet is gone: selecting the product removes this row, which presents it.
                    if let createdProductID {
                        onCreated(createdProductID)
                        dismiss()
                    }
                },
                content: {
                    NavigationStack {
                        MDProductFormView(
                            userSettings: userSettingsList.first,
                            queuedBarcode: barcode,
                            createBarcode: true,
                            createdProductID: $createdProductID
                        )
                    }
                }
            )
        }
    }
#endif

#Preview(traits: .previewData) {
    @Previewable @State var productID: Int? = -1

    NavigationStack {
        Form {
            ProductField(productID: $productID, description: "Product")
        }
    }
}
