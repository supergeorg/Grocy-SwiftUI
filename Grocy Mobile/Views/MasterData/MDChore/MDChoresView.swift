//
//  MDChoresView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDChoresView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The chores' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.chores)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDChoresView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDChore?
    #endif
    @State private var showAddChore: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var choreToDelete: MDChore? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    var mdChores: MDChores {
        let sortDescriptor = SortDescriptor<MDChore>(\.name)
        let predicate = #Predicate<MDChore> { chore in
            searchString.isEmpty || chore.name.localizedStandardContains(searchString)
        }

        let descriptor = FetchDescriptor<MDChore>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    var choresCount: Int {
        var descriptor = FetchDescriptor<MDChore>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private let dataToUpdate: [ObjectEntities] = [.chores]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private func deleteItem(itemToDelete: MDChore) {
        choreToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }

    private func deleteChore(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .chores, id: toDelID)
            GrocyLogger.info("Deleting chore was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting chore failed. \(error)")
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
            ForEach(mdChores, id: \.id) { chore in
                NavigationLink(value: chore) {
                    MDChoreRowView(chore: chore, userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: chore.id))
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: chore) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdChores.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            MasterDataTableView(
                items: mdChores.map { object in
                    MasterDataTableItem(
                        id: object.id,
                        name: object.name,
                        values: [.localized(object.periodType.localizationKey), .text(object.mdChoreDescription)]
                    )
                },
                columns: [
                    MasterDataTableColumn(id: "periodType", title: "Period type", webIndex: 2),
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 3),
                ],
                webTable: .chores,
                storageKey: "MDChoresView.tableColumns",
                onOpen: { id in openedObject = mdChores.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdChores.first(where: { $0.id == id }) {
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
                MDChoreFormView(existingChore: object)
            }
        #endif
        .overlay {
            if choresCount == 0 {
                ContentUnavailableView {
                    Label("No chores", systemImage: MySymbols.chores)
                } description: {
                    Text("No chore defined. Please create one.")
                } actions: {
                    Button("Create chore") {
                        showAddChore = true
                    }
                }
            } else if mdChores.isEmpty {
                ContentUnavailableView.search
            }
        }
        .sheet(
            isPresented: $showAddChore,
            content: {
                NavigationStack {
                    MDChoreFormView(isPopup: true)
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationDestination(
            for: MDChore.self,
            destination: { chore in
                MDChoreFormView(existingChore: chore)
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
        .alert(
            "Are you sure you want to delete chore \"\(choreToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = choreToDelete?.id {
                        Task {
                            await deleteChore(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(choreToDelete?.name ?? "")\"",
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
                            showAddChore.toggle()
                        },
                        label: {
                            Label("Create chore", systemImage: MySymbols.new)
                                .macHelp("Create chore")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .navigationTitle("Chores")
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDChoresView()
    }
}
