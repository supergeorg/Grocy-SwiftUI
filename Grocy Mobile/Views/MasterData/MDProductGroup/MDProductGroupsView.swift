//
//  MDProductGroupsView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDProductGroupsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The product groups' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.productGroups)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDProductGroupsView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDProductGroup?
    #endif
    @State private var showAddProductGroup: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var productGroupToDelete: MDProductGroup? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    // Fetch the data with a dynamic predicate
    var mdProductGroups: MDProductGroups {
        let sortDescriptor = SortDescriptor<MDProductGroup>(\.name)
        let predicate =
            searchString.isEmpty
            ? nil
            : #Predicate<MDProductGroup> { store in
                searchString == "" ? true : store.name.localizedStandardContains(searchString)
            }

        let descriptor = FetchDescriptor<MDProductGroup>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // Get the unfiltered count without fetching any data
    var mdProductGroupsCount: Int {
        var descriptor = FetchDescriptor<MDProductGroup>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.product_groups]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDProductGroup) {
        productGroupToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteProductGroup(toDelID: Int?) async {
        if let toDelID = toDelID {
            do {
                try await grocyVM.deleteMDObject(object: .product_groups, id: toDelID)
                GrocyLogger.info("Deleting product group was successful.")
                await updateData()
            } catch {
                GrocyLogger.error("Deleting product group failed. \(error)")
                if let apiError = error as? APIError {
                    deleteErrorMessage = apiError.displayMessage
                } else {
                    deleteErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private var objectsList: some View {
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        let productCounts = productCounts
        return List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(mdProductGroups, id: \.id) { productGroup in
                NavigationLink(
                    value: productGroup,
                    label: {
                        MDProductGroupRowView(
                            productGroup: productGroup,
                            productCount: productCounts[productGroup.id] ?? 0,
                            userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: productGroup.id)
                        )
                    }
                )
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: productGroup) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdProductGroups.map(\.id))
    }

    /// The number of products in each product group, by its ID.
    private var productCounts: [Int: Int] {
        // The products are synced by the stock overview and the products list.
        let products = (try? modelContext.fetch(FetchDescriptor<MDProduct>())) ?? []
        return Dictionary(grouping: products.compactMap(\.productGroupID), by: { $0 }).mapValues(\.count)
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            let productCounts = productCounts
            return MasterDataTableView(
                items: mdProductGroups.map { object in
                    MasterDataTableItem(
                        id: object.id,
                        name: object.name,
                        values: [.text(object.mdProductGroupDescription), .number(Double(productCounts[object.id] ?? 0))]
                    )
                },
                columns: [
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 2),
                    MasterDataTableColumn(id: "productCount", title: "Product count", webIndex: 3, isNumeric: true),
                ],
                webTable: .productGroups,
                storageKey: "MDProductGroupsView.tableColumns",
                onOpen: { id in openedObject = mdProductGroups.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdProductGroups.first(where: { $0.id == id }) {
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
                MDProductGroupFormView(existingProductGroup: object)
            }
        #endif
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if mdProductGroupsCount == 0 {
                    ContentUnavailableView {
                        Label("No product groups", systemImage: MySymbols.productGroup)
                    } description: {
                        Text("No product group defined. Please create one.")
                    } actions: {
                        Button("Create product group") {
                            showAddProductGroup = true
                        }
                    }
                } else if mdProductGroups.isEmpty {
                    ContentUnavailableView.search
                }
            }
        }
        .sheet(
            isPresented: $showAddProductGroup,
            content: {
                NavigationStack {
                    MDProductGroupFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationDestination(
            for: MDProductGroup.self,
            destination: { productGroup in
                MDProductGroupFormView(existingProductGroup: productGroup)
            }
        )
        .navigationTitle("Product groups")
        .task {
            await updateData()
        }
        .refreshable {
            await updateData()
        }
        .searchable(
            text: $searchString,
            prompt: "Search"
        )
        .animation(
            .default,
            value: mdProductGroups.count
        )
        .toolbar {
            #if os(macOS)
                ToolbarItem(placement: .listOptions) {
                    TableLayoutPicker(layout: $layout)
                }
            #endif
            #if os(macOS)
                MacReloadToolbarItems(isShown: layout == .table) { await updateData() }
            #endif
            ToolbarItem(placement: .primaryAction) {
                Button(
                    action: {
                        showAddProductGroup.toggle()
                    },
                    label: {
                        Label("Create product group", systemImage: MySymbols.new)
                            .macHelp("Create product group")
                    }
                )
            }
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        }
        .alert(
            "Are you sure you want to delete product group \"\(productGroupToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = productGroupToDelete?.id {
                        Task {
                            await deleteProductGroup(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(productGroupToDelete?.name ?? "")\"",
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
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDProductGroupsView()
    }
}
