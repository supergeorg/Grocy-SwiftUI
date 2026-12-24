//
//  MDUserFieldsView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 11.12.20.
//

import SwiftUI

struct MDUserFieldRowView: View {
    var userField: MDUserField

    var body: some View {
        VStack(alignment: .leading) {
            Text(userField.caption)
                .font(.headline)
            Text("\(Text("Name")): \(userField.name)")
            Text("\(Text("Entity")): \(userField.entity)")
            Text("\(Text("Type")): \(Text(LocalizedStringKey(UserFieldType(rawValue: userField.type)?.getDescription() ?? userField.type)))")
            if let sortNumber = userField.sortNumber {
                Text("\(Text("Sort number")): \(String(sortNumber))")
            }
        }
        .multilineTextAlignment(.leading)
    }
}

struct MDUserFieldsView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM

    @Environment(\.dismiss) var dismiss

    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDUserFieldsView.macLayout") private var layout: TableLayout = .table
        /// The ID of the userfield a double click in the table opens.
        @State private var openedObjectID: Int?
    #endif
    @State private var showAddUserField: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition

    @State private var shownEditPopover: MDUserField? = nil

    @State private var userFieldToDelete: MDUserField? = nil
    @State private var showDeleteConfirmation: Bool = false

    private let dataToUpdate: [ObjectEntities] = [.userfields]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private var filteredUserFields: MDUserFields {
        grocyVM.mdUserFields
            .filter {
                searchString.isEmpty
                    ? true : ($0.name.localizedCaseInsensitiveContains(searchString) || $0.caption.localizedCaseInsensitiveContains(searchString))
            }
            .sorted { ($0.entity, $0.sortNumber ?? .max, $0.caption) < ($1.entity, $1.sortNumber ?? .max, $1.caption) }
    }

    private func deleteItem(itemToDelete: MDUserField) {
        userFieldToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteUserField(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .userfields, id: toDelID)
            GrocyLogger.info("Deleting userfield was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting userfield failed. \(error)")
            reportActionFailure("Couldn't delete the userfield", error)
        }
    }

    var body: some View {
        if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
            bodyContent
        } else {
            ServerProblemView()
                .navigationTitle("Userfields")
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
                            showAddUserField.toggle()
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
            .navigationTitle("Userfields")
            .actionFailureAlert()
            .sheet(
                isPresented: self.$showAddUserField,
                content: {
                    NavigationStack {
                        MDUserFieldFormView(isNewUserField: true, showAddUserField: $showAddUserField)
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
            ForEach(filteredUserFields) { userField in
                NavigationLink(destination: MDUserFieldFormView(isNewUserField: false, userField: userField)) {
                    MDUserFieldRowView(userField: userField)
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: userField) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
    }

    #if os(macOS)
        /// The userfields as a table (experimental), with the same search: the columns of Grocy web's table.
        private var objectsTable: some View {
            MasterDataTableView(
                items: filteredUserFields.map { field in
                    MasterDataTableItem(
                        id: field.id,
                        name: field.name,
                        values: [
                            .text(field.entity),
                            .text(field.caption),
                            .localized(field.fieldType?.getDescription() ?? field.type),
                            field.sortNumber.map { .number(Double($0)) } ?? .text(""),
                        ]
                    )
                },
                columns: [
                    MasterDataTableColumn(id: "entity", title: "Entity", webIndex: 1),
                    MasterDataTableColumn(id: "caption", title: "Caption", webIndex: 3),
                    MasterDataTableColumn(id: "type", title: "Type", webIndex: 4),
                    MasterDataTableColumn(id: "sortNumber", title: "Sort number", webIndex: 5, isNumeric: true),
                ],
                webTable: .userfields,
                storageKey: "MDUserFieldsView.tableColumns",
                nameWebIndex: 2,
                onOpen: { id in openedObjectID = id },
                onDelete: { id in
                    if let object = grocyVM.mdUserFields.first(where: { $0.id == id }) {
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
                if let object = grocyVM.mdUserFields.first(where: { $0.id == id }) {
                    MDUserFieldFormView(isNewUserField: false, userField: object)
                }
            }
        #endif
        .overlay {
            if grocyVM.mdUserFields.isEmpty {
                EmptyDataView(objects: [.userfields]) {
                    ContentUnavailableView("No userfields found.", systemImage: MySymbols.userfields)
                }
            } else if filteredUserFields.isEmpty {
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
        .animation(.default, value: filteredUserFields.count)
        .alert(
            "Are you sure you want to delete user field \"\(userFieldToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if let toDelID = userFieldToDelete?.id {
                        Task {
                            await deleteUserField(toDelID: toDelID)
                        }
                    }
                }
            }
        )
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        MDUserFieldsView()
    }
}
