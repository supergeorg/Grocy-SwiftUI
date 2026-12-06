//
//  MDTaskCategoriesView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDTaskCategoriesView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.modelContext) private var modelContext

    /// The task categories' userfields that are shown in tables, which the list's rows show too.
    @State private var rowUserfields = TableUserfieldColumns(.taskCategories)
    @State private var searchString: String = ""
    #if os(macOS)
        @AppStorage("MDTaskCategoriesView.macLayout") private var layout: TableLayout = .table
        /// The object a double click in the table opens.
        @State private var openedObject: MDTaskCategory?
    #endif
    @State private var showAddTaskCategory: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition

    @State private var taskCategoryToDelete: MDTaskCategory? = nil
    @State private var showDeleteConfirmation: Bool = false
    @State private var deleteErrorMessage: String? = nil

    private let dataToUpdate: [ObjectEntities] = [.task_categories]

    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    // Fetch the data with a dynamic predicate
    var mdTaskCategories: MDTaskCategories {
        let sortDescriptor = SortDescriptor<MDTaskCategory>(\.name)
        let predicate =
            searchString.isEmpty
            ? nil
            : #Predicate<MDTaskCategory> { category in
                searchString == "" ? true : category.name.localizedStandardContains(searchString)
            }

        let descriptor = FetchDescriptor<MDTaskCategory>(
            predicate: predicate,
            sortBy: [sortDescriptor]
        )

        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // Get the unfiltered count without fetching any data
    var mdTaskCategoriesCount: Int {
        var descriptor = FetchDescriptor<MDTaskCategory>(
            sortBy: []
        )
        descriptor.fetchLimit = 0

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private func deleteItem(itemToDelete: MDTaskCategory) {
        taskCategoryToDelete = itemToDelete
        showDeleteConfirmation.toggle()
    }
    private func deleteTaskCategory(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .task_categories, id: toDelID)
            GrocyLogger.info("Deleting task category was successful.")
            await updateData()
        } catch {
            GrocyLogger.error("Deleting task category failed. \(error)")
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
            ForEach(mdTaskCategories, id: \.id) { taskCategory in
                NavigationLink(value: taskCategory) {
                    MDTaskCategoryRowView(taskCategory: taskCategory, userfields: rowUserfields.rowValues(fields: userfieldFields, objectID: taskCategory.id))
                }
                .swipeActions(
                    edge: .trailing,
                    allowsFullSwipe: true,
                    content: {
                        Button(
                            role: .destructive,
                            action: { deleteItem(itemToDelete: taskCategory) },
                            label: { Label("Delete", systemImage: MySymbols.delete) }
                        )
                    }
                )
            }
        }
        .tableUserfieldValues($rowUserfields, objectIDs: mdTaskCategories.map(\.id))
    }

    #if os(macOS)
        /// The list as a table (experimental), with the same search.
        private var objectsTable: some View {
            MasterDataTableView(
                items: mdTaskCategories.map { object in
                    MasterDataTableItem(id: object.id, name: object.name, values: [.text(object.mdTaskCategoryDescription)])
                },
                columns: [
                    MasterDataTableColumn(id: "description", title: "Description", webIndex: 2)
                ],
                webTable: .taskCategories,
                storageKey: "MDTaskCategoriesView.tableColumns",
                onOpen: { id in openedObject = mdTaskCategories.first(where: { $0.id == id }) },
                onDelete: { id in
                    if let object = mdTaskCategories.first(where: { $0.id == id }) {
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
                MDTaskCategoryFormView(existingTaskCategory: object)
            }
        #endif
        .overlay {
            if grocyVM.failedToLoadObjects.filter({ dataToUpdate.contains($0) }).count == 0 {
                if mdTaskCategoriesCount == 0 {
                    ContentUnavailableView {
                        Label("No task categories", systemImage: MySymbols.tasks)
                    } description: {
                        Text("No task category defined. Please create one.")
                    } actions: {
                        Button("Create task category") {
                            showAddTaskCategory = true
                        }
                    }
                } else if mdTaskCategories.isEmpty {
                    ContentUnavailableView.search
                }
            }
        }
        .sheet(
            isPresented: $showAddTaskCategory,
            content: {
                NavigationStack {
                    MDTaskCategoryFormView()
                }
                #if os(iOS)
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                #else
                    .presentationSizing(.form)
                #endif
            }
        )
        .navigationTitle("Task categories")
        .navigationDestination(
            for: MDTaskCategory.self,
            destination: { taskCategory in
                MDTaskCategoryFormView(existingTaskCategory: taskCategory)
            }
        )
        .task {
            await updateData()
        }
        .refreshable {
            await updateData()
        }
        .searchable(text: $searchString, prompt: "Search")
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
                            showAddTaskCategory.toggle()
                        },
                        label: {
                            Label("Create task category", systemImage: MySymbols.new)
                                .macHelp("Create task category")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .alert(
            "Are you sure you want to delete task category \"\(taskCategoryToDelete?.name ?? "")\"?",
            isPresented: $showDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let toDelID = taskCategoryToDelete?.id {
                        Task {
                            await deleteTaskCategory(toDelID: toDelID)
                        }
                    }
                }
            },
            message: {
                Text("This can't be undone.")
            }
        )
        .alert(
            "Couldn't delete \"\(taskCategoryToDelete?.name ?? "")\"",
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
        MDTaskCategoriesView()
    }
}
