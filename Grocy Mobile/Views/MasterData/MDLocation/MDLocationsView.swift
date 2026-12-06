//
//  MDLocationsView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 13.10.20.
//

import SwiftData
import SwiftUI

struct MDLocationsView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The locations' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.locations)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDLocationsView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDLocation?
    #endif
    @State private var showAddLocation: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var locationToDelete: MDLocation? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    // Fetch the data with a dynamic predicate
    var mdLocations: MDLocations {
        let sortDescriptor = SortDescriptor<MDLocation>(\.name)
        let predicate = #Predicate<MDLocation> { location in
            searchString.isEmpty || location.name.localizedStandardContains(searchString)
        }

        let descriptor = FetchDescriptor<MDLocation>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // Get the unfiltered count without fetching any data
    var mdLocationsCount: Int {
        var descriptor = FetchDescriptor<MDLocation>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.locations]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDLocation) {
        locationToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }

    private func deleteLocation(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .locations, id: toDelID)
            GrocyLogger.info("Deleting location was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting location failed. \(error)")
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
            ForEach(mdLocations, id: \.id) { location in
                NavigationLink(value: location) {
                    MDLocationRowView(location: location, userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: location.id))
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: location) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdLocations.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            MasterDataTableView(
                items: mdLocations.map { object in
                    MasterDataTableItem(id: object.id, name: object.name, values: [.text(object.mdLocationDescription)])
                },
                columns: [
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 2)
                ],
                webTable: .locations,
                storageKey: "MDLocationsView.tableColumns",
                onOpen: { id in openedObject = mdLocations.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdLocations.first(where: { $0.id == id }) {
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
        if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
            content
        } else {
            ServerProblemView()
        }
    }

    var content: some View {
        // A group, so the list or the table gets the overlay, the toolbar and the sheets.
        Group {
            objectsContent
        }
        #if os(macOS)
            .navigationDestination(item: $openedObject) { object in
                MDLocationFormView(existingLocation: object)
            }
        #endif
        .overlay {
            if mdLocationsCount == 0 {
                ContentUnavailableView {
                    Label("No locations", systemImage: MySymbols.location)
                } description: {
                    Text("No location defined. Please create one.")
                } actions: {
                    Button("Create location") {
                        showAddLocation = true
                    }
                }
            } else if mdLocations.isEmpty {
                ContentUnavailableView.search
            }
        }
        .sheet(
            isPresented: $showAddLocation,
            content: {
                NavigationStack {
                    MDLocationFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationDestination(
            for: MDLocation.self,
            destination: { location in
                MDLocationFormView(existingLocation: location)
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
            value: mdLocations.count
        )
        .alert(
            "Are you sure you want to delete location \"\(locationToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = locationToDelete?.id {
                        Task {
                            await deleteLocation(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(locationToDelete?.name ?? "")\"",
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
                            showAddLocation.toggle()
                        },
                        label: {
                            Label("Create location", systemImage: MySymbols.new)
                                .macHelp("Create location")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .navigationTitle("Locations")
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDLocationsView()
    }
}
