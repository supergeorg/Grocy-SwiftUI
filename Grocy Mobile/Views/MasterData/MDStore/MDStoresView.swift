//
//  MDStoresView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDStoresView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The stores' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.stores)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDStoresView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDStore?
    #endif
    @State private var showAddStore: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var storeToDelete: MDStore? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    // Fetch the data with a dynamic predicate
    var mdStores: MDStores {
        let sortDescriptor = SortDescriptor<MDStore>(\.name)
        let predicate =
            searchString.isEmpty
            ? nil
            : #Predicate<MDStore> { store in
                searchString == "" ? true : store.name.localizedStandardContains(searchString)
            }

        let descriptor = FetchDescriptor<MDStore>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // Get the unfiltered count without fetching any data
    var mdStoresCount: Int {
        var descriptor = FetchDescriptor<MDStore>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.shopping_locations]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDStore) {
        storeToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }

    private func deleteStore(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .shopping_locations, id: toDelID)
            GrocyLogger.info("Deleting store was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting store failed. \(error)")
            if let apiError = error as? APIError {
                deleteErrorMessage = apiError.displayMessage
            } else {
                deleteErrorMessage = error.localizedDescription
            }
        }
    }

    private var objectsList: some View {
        let userfieldFields = rowUserfields.fields(grocyVM: grocyVM)
        return List {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count > 0 {
                ServerProblemView()
            }
            ForEach(mdStores, id: \.id) { store in
                NavigationLink(value: store) {
                    MDStoreRowView(store: store, userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: store.id))
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: store) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdStores.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            MasterDataTableView(
                items: mdStores.map { object in
                    MasterDataTableItem(id: object.id, name: object.name, values: [.text(object.mdStoreDescription)])
                },
                columns: [
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 2)
                ],
                webTable: .stores,
                storageKey: "MDStoresView.tableColumns",
                onOpen: { id in openedObject = mdStores.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdStores.first(where: { $0.id == id }) {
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
                MDStoreFormView(existingStore: object)
            }
        #endif
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if mdStoresCount == 0 {
                    ContentUnavailableView {
                        Label("No stores", systemImage: MySymbols.store)
                    } description: {
                        Text("No store defined. Please create one.")
                    } actions: {
                        Button("Create store") {
                            showAddStore = true
                        }
                    }
                } else if mdStores.isEmpty {
                    ContentUnavailableView.search
                }
            }
        }
        .sheet(
            isPresented: $showAddStore,
            content: {
                NavigationStack {
                    MDStoreFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationDestination(
            for: MDStore.self,
            destination: { store in
                MDStoreFormView(existingStore: store)
            }
        )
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
            value: mdStores.count
        )
        .alert(
            "Are you sure you want to delete store \"\(storeToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = storeToDelete?.id {
                        Task {
                            await deleteStore(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(storeToDelete?.name ?? "")\"",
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
                            showAddStore.toggle()
                        },
                        label: {
                            Label("Create store", systemImage: MySymbols.new)
                                .macHelp("Create store")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .navigationTitle("Stores")
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDStoresView()
    }
}
