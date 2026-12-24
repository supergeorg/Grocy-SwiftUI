//
//  MDUserEntitiesView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 14.12.20.
//

import SwiftUI

struct MDUserEntityRowView: View {
    var userEntity: MDUserEntity

    var body: some View {
        VStack(alignment: .leading) {
            Text(userEntity.caption)
                .font(.headline)
            Text(userEntity.name)
        }
        .multilineTextAlignment(.leading)
    }
}

struct MDUserEntitiesView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM

    @Environment(\.dismiss) var dismiss

    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDUserEntitiesView.macLayout") private var layout: TableLayout = .table
        /// The ID of the user entity whose records a double click in the table opens.
        @State private var openedObjectID: Int?
        /// The ID of the user entity the table's context menu edits.
        @State private var editedObjectID: Int?
    #endif
    @State private var showAddUserEntity: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition

    @State private var shownEditPopover: MDUserEntity? = nil

    @State private var userEntityToDelete: MDUserEntity? = nil
    @State private var showDeleteConfirmation: Bool = false

    private let dataToUpdate: [ObjectEntities] = [.userentities]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private var filteredUserEntities: MDUserEntities {
        grocyVM.mdUserEntities
            .filter {
                searchString.isEmpty
                    ? true : ($0.name.localizedCaseInsensitiveContains(searchString) || $0.caption.localizedCaseInsensitiveContains(searchString))
            }
    }

    private func deleteItem(itemToDelete: MDUserEntity) {
        userEntityToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteUserEntity(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .userentities, id: toDelID)
            GrocyLogger.info("Deleting user entity was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting user entity failed. \(error)")
            reportActionFailure("Couldn't delete the user entity", error)
        }
    }

    var body: some View {
        if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
            bodyContent
        } else {
            ServerProblemView()
                .navigationTitle("Userentities")
        }
    }

    var bodyContent: some View {
        content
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
                            showAddUserEntity.toggle()
                        },
                        label: {
                            Label("Create", systemImage: MySymbols.new)
                                .macHelp("Create")
                        }
                    )
                }
                #if os(iOS)
                    .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
                #endif
            }
            .navigationTitle("Userentities")
            .actionFailureAlert()
            .sheet(
                isPresented: self.$showAddUserEntity,
                content: {
                    NavigationStack {
                        MDUserEntityFormView(isNewUserEntity: true, showAddUserEntity: $showAddUserEntity)
                    }
                    #if os(iOS)
                        .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                    #else
                        .presentationSizing(.form)
                    #endif
                }
            )
    }

    private var objectsList: some View {
        List {
            ForEach(filteredUserEntities) { userEntity in
                NavigationLink(destination: UserObjectsView(userEntity: userEntity)) {
                    MDUserEntityRowView(userEntity: userEntity)
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: userEntity) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
    }

    #if os(macOS)
        /// The user entities as a table (experimental), with the same search: the columns of Grocy web's table.
        private var objectsTable: some View {
            MasterDataTableView(
                items: filteredUserEntities.map { entity in
                    MasterDataTableItem(id: entity.id, name: entity.name, values: [.text(entity.caption)])
                },
                columns: [
                    MasterDataTableColumn(id: "caption", title: "Caption", webIndex: 2)
                ],
                webTable: .userEntities,
                storageKey: "MDUserEntitiesView.tableColumns",
                openTitle: "Open",
                openSystemImage: MySymbols.userEntities,
                onOpen: { id in openedObjectID = id },
                onEdit: { id in editedObjectID = id },
                onDelete: { id in
                    if let object = grocyVM.mdUserEntities.first(where: { $0.id == id }) {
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

    var content: some View {
        // A group, so the list or the table gets the overlay, the search and the alert.
        Group {
            objectsContent
        }
        #if os(macOS)
            .navigationDestination(item: $openedObjectID) { id in
                if let object = grocyVM.mdUserEntities.first(where: { $0.id == id }) {
                    UserObjectsView(userEntity: object)
                }
            }
            .navigationDestination(item: $editedObjectID) { id in
                if let object = grocyVM.mdUserEntities.first(where: { $0.id == id }) {
                    MDUserEntityFormView(isNewUserEntity: false, userEntity: object)
                }
            }
        #endif
        .overlay {
            if grocyVM.mdUserEntities.isEmpty {
                EmptyDataView(objects: [.userentities]) {
                    ContentUnavailableView("No userentities found.", systemImage: MySymbols.userEntities)
                }
            } else if filteredUserEntities.isEmpty {
                ContentUnavailableView.search
            }
        }
        .task {
            await updateData()
        }
        .searchable(text: $searchString)
        .refreshable {
            await grocyVM.refresh { await updateData() }
        }
        .animation(.default, value: filteredUserEntities.count)
        .alert(
            "Are you sure you want to delete userentity \"\(userEntityToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if let toDelID = userEntityToDelete?.id {
                        Task {
                            await deleteUserEntity(toDelID: toDelID)
                        }
                    }
                }
            }
        )
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDUserEntitiesView()
    }
}
