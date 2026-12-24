//
//  MDBarcodesView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 03.12.20.
//

import SwiftData
import SwiftUI

struct MDBarcodesView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM

    @State private var searchString: String = ""

    var product: MDProduct

    @State private var productBarcodeToDelete: MDProductBarcode? = nil
    @State private var showDeleteConfirmation: Bool = false

    @State private var showAddBarcode: Bool = false

    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var mdStores: MDStores

    private var barcodesDescriptor: FetchDescriptor<MDProductBarcode> {
        let productID = product.id
        return FetchDescriptor<MDProductBarcode>(
            predicate: #Predicate<MDProductBarcode> { $0.productID == productID },
            sortBy: [SortDescriptor(\.barcode)]
        )
    }

    private let dataToUpdate: [ObjectEntities] = [.product_barcodes]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDProductBarcode) {
        productBarcodeToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteProductBarcode(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .product_barcodes, id: toDelID)
            GrocyLogger.info("Deleting barcode was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting barcode failed. \(error)")
            reportActionFailure("Couldn't delete the barcode", error)
        }
    }

    var body: some View {
        // Queried with the product, so the list follows every sync.
        QueryResults(barcodesDescriptor) { allBarcodes in
            let mdProductBarcodes = searchString.isEmpty ? allBarcodes : allBarcodes.filter { $0.barcode.contains(searchString) }
            List {
                if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                    ServerProblemView()
                }
                ForEach(mdProductBarcodes, id: \.id) { productBarcode in
                    NavigationLink(
                        value: productBarcode,
                        label: {
                            MDBarcodeRowView(
                                barcode: productBarcode,
                                quantityUnit: mdQuantityUnits.first(where: { $0.id == productBarcode.quID }),
                                store: mdStores.first(where: { $0.id == productBarcode.storeID })
                            )
                        }
                    )
                    .swipeActions(
                        edge: .trailing,
                        allowsFullSwipe: true,
                        content: {
                            Button(
                                role: .destructive,
                                action: { deleteItem(itemToDelete: productBarcode) },
                                label: { Label("Delete", systemImage: MySymbols.delete) }
                            )
                        }
                    )
                }
            }
            .overlay {
                if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                    if allBarcodes.isEmpty {
                        EmptyDataView(objects: [.product_barcodes]) {
                            ContentUnavailableView("No barcodes found.", systemImage: MySymbols.barcode)
                        }
                    } else if mdProductBarcodes.isEmpty {
                        ContentUnavailableView.search
                    }
                }
            }
            .animation(.default, value: mdProductBarcodes.count)
        }
        .navigationTitle("Barcodes")
        .actionFailureAlert()
        .task {
            await updateData()
        }
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .searchable(text: $searchString)
        .toolbar(content: {
            ToolbarItem(
                placement: .primaryAction,
                content: {
                    Button(
                        action: {
                            showAddBarcode.toggle()
                        },
                        label: {
                            Image(systemName: MySymbols.new)
                        }
                    )
                    .accessibilityLabel(Text("Add barcode"))
                    .macHelp("Add barcode")
                }
            )
        })
        .alert(
            "Do you really want to delete this barcode?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if let toDelID = productBarcodeToDelete?.id {
                        Task {
                            await deleteProductBarcode(toDelID: toDelID)
                        }
                    }
                }
            },
            message: { Text(productBarcodeToDelete?.barcode ?? "Name not found") }
        )
        .sheet(
            isPresented: $showAddBarcode,
            content: {
                NavigationStack {
                    MDBarcodeFormView(product: product)
                }
                .presentationSizing(.form)
            }
        )
        .navigationDestination(
            for: MDProductBarcode.self,
            destination: { productBarcode in
                MDBarcodeFormView(product: product, existingBarcode: productBarcode)
            }
        )
    }
}
