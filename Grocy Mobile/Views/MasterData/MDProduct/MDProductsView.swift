//
//  MDProductsView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDProductsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    @Query var mdLocations: MDLocations
    @Query var mdProductGroups: MDProductGroups
    /// For the rows' and the table's quantity units and stores.
    @Query var mdQuantityUnits: MDQuantityUnits
    @Query var mdStores: MDStores
    @Query var userSettingsList: GrocyUserSettingsList
    var userSettings: GrocyUserSettings? {
        userSettingsList.first
    }

    /// The products' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.products)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDProductsView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDProduct?
    #endif
    @State private var showAddProduct: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var productToDelete: MDProduct? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil
    @State private var copiedProduct: MDProduct? = nil
    @State private var copyErrorMessage: String? = nil
    /// Shows a product's overview (and the stock actions it offers) in a sheet, like the stock overview.
    @State private var stockInteractionRouter = StockInteractionNavigationRouter()
    /// The product a merge starts from, as the product to keep.
    @State private var productToMerge: MergeRequest?

    private struct MergeRequest: Identifiable {
        var productID: Int
        var id: Int { productID }
    }

    /// All products, queried, so the list follows every sync.
    @Query(sort: \MDProduct.name) private var allProducts: MDProducts

    /// The search runs in the store, which is faster than filtering thousands of products here.
    var mdProducts: MDProducts {
        guard let searchPredicate else { return allProducts }
        return (try? modelContext.fetch(FetchDescriptor<MDProduct>(predicate: searchPredicate, sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    private var searchPredicate: Predicate<MDProduct>? {
        searchString.isEmpty
            ? nil
            : #Predicate<MDProduct> { store in
                store.name.localizedStandardContains(searchString)
            }
    }

    /// The number of products the search finds, counted without fetching them.
    private var searchResultCount: Int {
        guard let searchPredicate else { return allProducts.count }
        return (try? modelContext.fetchCount(FetchDescriptor<MDProduct>(predicate: searchPredicate))) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.products, .locations, .product_groups, .quantity_units, .shopping_locations]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDProduct) {
        productToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteProduct(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .products, id: toDelID)
            GrocyLogger.info("Deleting product was successful.")
            await grocyVM.requestData(objects: [.products, .product_barcodes])
        } catch {
            GrocyLogger.error("Deleting product failed. \(error)")
            if let apiError = error as? APIError {
                deleteErrorMessage = apiError.displayMessage
            } else {
                deleteErrorMessage = error.localizedDescription
            }
        }
    }

    /// Copies the product on the server and opens the copy's form in a sheet, like Grocy's web product list opens its edit page.
    private func copyProduct(_ product: MDProduct) async {
        do {
            let copyID = try await grocyVM.copyProduct(productID: product.id)
            GrocyLogger.info("Copying product \(product.id) was successful.")
            // The copy brings its own unit conversions.
            await grocyVM.requestData(objects: [.products, .quantity_unit_conversions])
            copiedProduct = try? modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate<MDProduct> { $0.id == copyID })).first
        } catch {
            GrocyLogger.error("Copying product failed. \(error)")
            if let apiError = error as? APIError {
                copyErrorMessage = apiError.displayMessage
            } else {
                copyErrorMessage = error.localizedDescription
            }
        }
    }

    /// Opens the product's overview, like the stock overview does; also for a product that isn't in stock.
    private func showOverview(of product: MDProduct) {
        let productID = product.id
        let stockElement =
            (try? modelContext.fetch(FetchDescriptor<StockElement>(predicate: #Predicate<StockElement> { $0.productID == productID })).first)
            ?? StockElement(notInStock: product)
        stockInteractionRouter.present(.productOverview(stockElement: stockElement))
    }

    private var objectsList: some View {
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        let mdProducts = self.mdProducts
        let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let productGroupsByID = Dictionary(mdProductGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let storesByID = Dictionary(mdStores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(mdProducts, id: \.id) { product in
                NavigationLink(value: product) {
                    MDProductRowView(
                        product: product,
                        location: locationsByID[product.locationID],
                        productGroup: product.productGroupID.flatMap { productGroupsByID[$0] },
                        store: product.storeID.flatMap { storesByID[$0] },
                        quantityUnitStock: quantityUnitsByID[product.quIDStock],
                        quantityUnitPurchase: quantityUnitsByID[product.quIDPurchase],
                        userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: product.id)
                    )
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: product) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
                .swipeActions(edge: .leading) {
                    Button("Product overview", systemImage: MySymbols.info) {
                        showOverview(of: product)
                    }
                    .tint(.accentColor)
                }
                .contextMenu {
                    Button("Product overview", systemImage: MySymbols.info) {
                        showOverview(of: product)
                    }
                    Button {
                        Task { await copyProduct(product) }
                    } label: {
                        Label("Copy", systemImage: MySymbols.duplicate)
                    }
                    Button("Merge", systemImage: MySymbols.merge) {
                        productToMerge = MergeRequest(productID: product.id)
                    }
                    Button(role: .destructive) {
                        deleteItem(itemToDelete: product)
                    } label: {
                        Label("Delete", systemImage: MySymbols.delete)
                    }
                }
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdProducts.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            let mdProducts = self.mdProducts
            let quantityUnitsByID = Dictionary(mdQuantityUnits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let locationsByID = Dictionary(mdLocations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let productGroupsByID = Dictionary(mdProductGroups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let storesByID = Dictionary(mdStores.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return MasterDataTableView(
                items: mdProducts.map { object in
                    MasterDataTableItem(
                        id: object.id,
                        name: object.name,
                        values: [
                            .text(locationsByID[object.locationID]?.name ?? ""),
                            .number(object.minStockAmount),
                            .text(quantityUnitsByID[object.quIDPurchase]?.name ?? ""),
                            .text(quantityUnitsByID[object.quIDStock]?.name ?? ""),
                            .text(object.productGroupID.flatMap { productGroupsByID[$0] }?.name ?? ""),
                            .text(object.storeID.flatMap { storesByID[$0] }?.name ?? ""),
                            .text(GrocyCode(entityType: .product, entityID: object.id, stockID: nil).string),
                            .productPicture(object.pictureFileName ?? ""),
                        ],
                        nameBadge: (object.pictureFileName ?? "").isEmpty
                            ? nil : MasterDataTableNameBadge(systemImage: MySymbols.picture, help: "This product has a picture")
                    )
                },
                columns: [
                    MasterDataTableColumn(id: "location", title: "Location", webIndex: 2),
                    MasterDataTableColumn(id: "minStockAmount", title: "Min. stock amount", webIndex: 3, isNumeric: true),
                    MasterDataTableColumn(id: "quantityUnitPurchase", title: "Default quantity unit purchase", webIndex: 4),
                    MasterDataTableColumn(id: "quantityUnitStock", title: "Quantity unit stock", webIndex: 5),
                    MasterDataTableColumn(id: "productGroup", title: "Product group", webIndex: 6),
                    MasterDataTableColumn(id: "defaultStore", title: "Default store", webIndex: 7, isHiddenByDefault: true),
                    MasterDataTableColumn(id: "grocycode", title: "Grocycode", webIndex: 8, isHiddenByDefault: true),
                    MasterDataTableColumn(id: "picture", title: "Product picture", webIndex: 9, isHiddenByDefault: true),
                ],
                webTable: .products,
                storageKey: "MDProductsView.tableColumns",
                onOpen: { id in openedObject = mdProducts.first(where: { $0.id == id }) },
                actions: [
                    MasterDataTableAction(title: "Product overview", systemImage: MySymbols.info) { id in
                        if let object = mdProducts.first(where: { $0.id == id }) {
                            showOverview(of: object)
                        }
                    },
                    MasterDataTableAction(title: "Merge", systemImage: MySymbols.merge) { id in
                        productToMerge = MergeRequest(productID: id)
                    },
                ],
                onCopy: { id in
                    if let object = mdProducts.first(where: { $0.id == id }) {
                        Task { await copyProduct(object) }
                    }
                },
                onDelete: { id in
                    if let object = mdProducts.first(where: { $0.id == id }) {
                        deleteItem(itemToDelete: object)
                    }
                }
            )
        }
    #endif

    @ViewBuilder
    private var objectsContent: some View {
        #if os(macOS)
            if layout == .table {
                objectsTable
            } else {
                objectsList
            }
        #else
            objectsList
        #endif
    }

    var body: some View {
        // A group, so the list or the table gets the overlay, the toolbar and the sheets.
        Group {
            objectsContent
        }
        #if os(macOS)
            .navigationDestination(item: $openedObject) { object in
                MDProductFormView(existingProduct: object, userSettings: userSettings)
            }
        #endif
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if allProducts.isEmpty {
                    EmptyDataView(objects: [.products]) {
                        ContentUnavailableView {
                            Label("No products", systemImage: MySymbols.product)
                        } actions: {
                            Button("Create product") {
                                showAddProduct = true
                            }
                        }
                    }
                } else if searchResultCount == 0 {
                    ContentUnavailableView.search
                }
            }
        }
        .task {
            await updateData()
        }
        .searchable(text: $searchString)
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .animation(
            .default,
            value: searchResultCount
        )
        .alert(
            "Are you sure you want to delete product \"\(productToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = productToDelete?.id {
                        Task {
                            await deleteProduct(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't copy the product",
            isPresented: Binding(
                get: { copyErrorMessage != nil },
                set: { if !$0 { copyErrorMessage = nil } }
            ),
            actions: {
                Button("OK", role: .cancel) {}
            },
            message: {
                Text(copyErrorMessage ?? "")
            }
        )
        .alert(
            "Couldn't delete \"\(productToDelete?.name ?? "")\"",
            isPresented: Binding(
                get: { deleteErrorMessage != nil },
                set: { if !$0 { deleteErrorMessage = nil } }
            ),
            actions: {
                Button("OK", role: .cancel) {}
            },
            message: {
                Text(deleteErrorMessage ?? "")
            }
        )
        .toolbar(content: {
            #if os(macOS)
                ToolbarItem(placement: .listOptions) {
                    TableLayoutPicker(layout: $layout)
                }
            #endif
            #if os(macOS)
                MacReloadToolbarItems(isShown: layout == .table) { await updateData() }
            #endif
            ToolbarItem(
                placement: .primaryAction,
                content: {
                    Button(
                        action: {
                            showAddProduct.toggle()
                        },
                        label: {
                            Label("Create product", systemImage: MySymbols.new)
                                .macHelp("Create product")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .navigationTitle("Products")
        .actionFailureAlert()
        .stockInteractionSheet(router: stockInteractionRouter)
        .sheet(item: $productToMerge) { request in
            NavigationStack {
                MDProductMergeView(productToKeepID: request.productID)
            }
            #if os(macOS)
                .presentationSizing(.form)
            #endif
        }
        .sheet(
            isPresented: $showAddProduct,
            content: {
                NavigationStack {
                    MDProductFormView(userSettings: userSettings)
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        // A sheet, like creating a product: the copy is a new product. Pushed from here with `navigationDestination(item:)`,
        // the form never appeared in the path-driven stacks (this list is itself pushed by value) and the app hung,
        // rebuilding the form without end.
        .sheet(item: $copiedProduct) { product in
            NavigationStack {
                MDProductFormView(existingProduct: product, userSettings: userSettings)
                    .toolbar {
                        // The copy is already on the server, so there's nothing to cancel, only the sheet to close.
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) {
                                copiedProduct = nil
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
            }
            #if os(macOS)
                .presentationSizing(.form)
            #endif
        }
        .navigationDestination(
            for: MDProduct.self,
            destination: { product in
                MDProductFormView(existingProduct: product, userSettings: userSettings)
            }
        )
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDProductsView()
    }
}
