//
//  MDQuantityUnitsView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDQuantityUnitsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The quantity units' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.quantityUnits)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDQuantityUnitsView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDQuantityUnit?
    #endif
    @State private var showAddQuantityUnit: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var quantityUnitToDelete: MDQuantityUnit? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    // Fetch the data with a dynamic predicate
    var mdQuantityUnits: MDQuantityUnits {
        let sortDescriptor = SortDescriptor<MDQuantityUnit>(\.name)
        let predicate =
            searchString.isEmpty
            ? nil
            : #Predicate<MDQuantityUnit> { store in
                searchString == "" ? true : (store.name.localizedStandardContains(searchString) || store.namePlural.localizedStandardContains(searchString))
            }

        let descriptor = FetchDescriptor<MDQuantityUnit>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // Get the unfiltered count without fetching any data
    var mdQuantityUnitsCount: Int {
        var descriptor = FetchDescriptor<MDQuantityUnit>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.quantity_units]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDQuantityUnit) {
        quantityUnitToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteQuantityUnit(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .quantity_units, id: toDelID)
            GrocyLogger.info("Deleting quantity unit was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting quantity unit failed. \(error)")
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
            ForEach(mdQuantityUnits, id: \.id) { quantityUnit in
                NavigationLink(value: quantityUnit) {
                    MDQuantityUnitRowView(quantityUnit: quantityUnit, userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: quantityUnit.id))
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: quantityUnit) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdQuantityUnits.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            MasterDataTableView(
                items: mdQuantityUnits.map { object in
                    MasterDataTableItem(id: object.id, name: object.name, values: [.text(object.mdQuantityUnitDescription)])
                },
                columns: [
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 2)
                ],
                webTable: .quantityUnits,
                storageKey: "MDQuantityUnitsView.tableColumns",
                onOpen: { id in openedObject = mdQuantityUnits.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdQuantityUnits.first(where: { $0.id == id }) {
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
                MDQuantityUnitFormView(existingQuantityUnit: object)
            }
        #endif
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if mdQuantityUnitsCount == 0 {
                    ContentUnavailableView {
                        Label("No quantity units", systemImage: MySymbols.quantityUnit)
                    } actions: {
                        Button("Create quantity unit") {
                            showAddQuantityUnit = true
                        }
                    }
                } else if mdQuantityUnits.isEmpty {
                    ContentUnavailableView.search
                }
            }
        }
        .sheet(
            isPresented: $showAddQuantityUnit,
            content: {
                NavigationStack {
                    MDQuantityUnitFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationDestination(
            for: MDQuantityUnit.self,
            destination: { quantityUnit in
                MDQuantityUnitFormView(existingQuantityUnit: quantityUnit)
            }
        )
        .navigationTitle("Quantity units")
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
                        showAddQuantityUnit.toggle()
                    },
                    label: {
                        Label("Create quantity unit", systemImage: MySymbols.new)
                            .macHelp("Create quantity unit")
                    }
                )
            }
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        }
        .animation(
            .default,
            value: mdQuantityUnits.count
        )
        .alert(
            "Are you sure you want to delete quantity unit \"\(quantityUnitToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = quantityUnitToDelete?.id {
                        Task {
                            await deleteQuantityUnit(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(quantityUnitToDelete?.name ?? "")\"",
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
        MDQuantityUnitsView()
    }
}
