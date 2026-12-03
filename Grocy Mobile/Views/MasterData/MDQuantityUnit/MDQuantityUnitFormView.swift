//
//  MDQuantityUnitFormView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 17.11.20.
//

import SwiftData
import SwiftUI

struct MDQuantityUnitFormView: View {
    @Environment(\.reportActionFailure) private var reportActionFailure
    @Environment(GrocyViewModel.self) private var grocyVM

    @Query(sort: \MDQuantityUnit.id, order: .forward) var mdQuantityUnits: MDQuantityUnits
    @Query(sort: \MDQuantityUnitConversion.id, order: .forward) var mdQuantityUnitConversions: MDQuantityUnitConversions

    @Environment(\.dismiss) var dismiss

    @State private var isProcessing: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil
    @State private var userfieldChanges = UserfieldChanges()

    var existingQuantityUnit: MDQuantityUnit?
    @State private var quantityUnit: MDQuantityUnit
    /// Set to the new unit's ID after it was created, e.g. to select it in the form that opened this one.
    @Binding var createdQuantityUnitID: Int?

    @State private var showAddQuantityUnitConversion: Bool = false
    /// The conversion edited in a sheet on the Mac.
    @State private var conversionToEdit: MDQuantityUnitConversion?

    @State private var conversionToDelete: MDQuantityUnitConversion? = nil
    @State private var showConversionDeleteAlert: Bool = false

    @State private var isNameCorrect: Bool = false
    private func checkNameCorrect() -> Bool {
        let foundQuantityUnit = mdQuantityUnits.first(where: { $0.name == quantityUnit.name })
        return !(quantityUnit.name.isEmpty || (foundQuantityUnit != nil && foundQuantityUnit!.id != quantityUnit.id))
    }

    init(existingQuantityUnit: MDQuantityUnit? = nil, name: String = "", namePlural: String = "", createdQuantityUnitID: Binding<Int?> = .constant(nil)) {
        self.existingQuantityUnit = existingQuantityUnit
        self.quantityUnit = existingQuantityUnit ?? MDQuantityUnit(name: name, namePlural: namePlural)
        _createdQuantityUnitID = createdQuantityUnitID
    }

    private let dataToUpdate: [ObjectEntities] = [.quantity_units, .quantity_unit_conversions, .userfields]
    private func updateData() async {
        await grocyVM.requestData(objects: dataToUpdate)
    }

    private var quConversions: MDQuantityUnitConversions {
        if let existingQuantityUnit = existingQuantityUnit {
            return mdQuantityUnitConversions.filter({ $0.fromQuID == existingQuantityUnit.id })
        } else {
            return []
        }
    }

    private func finishForm() {
        self.dismiss()
    }

    private func markDeleteQUConversion(conversion: MDQuantityUnitConversion) {
        conversionToDelete = conversion
        showConversionDeleteAlert.toggle()
    }
    private func deleteQUConversion(toDelID: Int) async {
        do {
            try await grocyVM.deleteMDObject(object: .quantity_unit_conversions, id: toDelID)
            GrocyLogger.info("QU conversion delete successful.")
            await grocyVM.requestData(objects: [.quantity_unit_conversions])
        } catch {
            GrocyLogger.error("QU conversion delete failed. \(error)")
            reportActionFailure("Couldn't delete the conversion", error)
        }
    }

    private func saveQuantityUnit() async {
        if quantityUnit.id == -1 {
            do {
                quantityUnit.id = try grocyVM.findNextID(.quantity_units)
            } catch {
                GrocyLogger.error("Failed to get next ID: \(error)")
                return
            }
        }
        isProcessing = true
        isSuccessful = nil
        do {
            try quantityUnit.modelContext?.save()
            if existingQuantityUnit == nil {
                let creation = try await grocyVM.postMDObject(object: .quantity_units, content: quantityUnit)
                await updateData()
                createdQuantityUnitID = creation.createdObjectID
            } else {
                try await grocyVM.putMDObjectWithID(object: .quantity_units, id: quantityUnit.id, content: quantityUnit)
            }
            try await grocyVM.saveUserfields(entity: ObjectEntities.quantity_units.rawValue, objectID: quantityUnit.id, changes: userfieldChanges)
            GrocyLogger.info("Quantity unit \(quantityUnit.name) successful.")
            await updateData()
            isSuccessful = true
        } catch {
            GrocyLogger.error("Quantity unit \(quantityUnit.name) failed. \(error)")
            if let apiError = error as? APIError {
                errorMessage = apiError.displayMessage
            } else {
                errorMessage = error.localizedDescription
            }
            isSuccessful = false
        }
        isProcessing = false
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage = errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }
            MyTextField(
                textToEdit: $quantityUnit.name,
                description: "Name",
                subtitle: "(\(Text("in singular form")))",
                isCorrect: $isNameCorrect,
                leadingIcon: MySymbols.name,
                emptyMessage: "A name is required",
                errorMessage: "Name already exists"
            )
            MyTextField(
                textToEdit: $quantityUnit.namePlural,
                description: "Name",
                subtitle: "(\(Text("in plural form")))",
                isCorrect: Binding.constant(true),
                leadingIcon: MySymbols.name
            )
            MyToggle(
                isOn: $quantityUnit.active,
                description: "Active",
                icon: MySymbols.active
            )
            MyTextEditor(
                textToEdit: $quantityUnit.mdQuantityUnitDescription,
                description: "Description",
                leadingIcon: MySymbols.description
            )

            if existingQuantityUnit != nil {
                Section(
                    content: {
                        ForEach(quConversions, id: \.id) { quConversion in
                            FormItemRow(
                                value: quConversion,
                                onEdit: { conversionToEdit = quConversion },
                                onDelete: { markDeleteQUConversion(conversion: quConversion) }
                            ) {
                                Text(
                                    "\(quConversion.factor.formattedAmount) \(mdQuantityUnits.first(where: { $0.id == quConversion.toQuID })?.name ?? "\(quConversion.id)")"
                                )
                            }
                        }
                    },
                    header: {
                        VStack(alignment: .leading) {
                            HStack(alignment: .top) {
                                Text("Default conversions")
                                Spacer()
                                Button(
                                    action: {
                                        showAddQuantityUnitConversion.toggle()
                                    },
                                    label: {
                                        Label("Create QU conversion", systemImage: MySymbols.new)
                                    }
                                )
                            }
                            Text("1 \(quantityUnit.name) is the same as...")
                                .italic()
                        }
                    }
                )
            }
            UserfieldsSection(entity: ObjectEntities.quantity_units.rawValue, objectID: existingQuantityUnit?.id, changes: $userfieldChanges)
        }
        .formStyle(.grouped)
        .sheet(
            isPresented: $showAddQuantityUnitConversion,
            content: {
                NavigationStack {
                    MDQuantityUnitConversionFormView(quantityUnit: quantityUnit)
                }
                #if os(macOS)
                    .presentationSizing(.form)
                #endif
            }
        )
        #if os(macOS)
            .sheet(item: $conversionToEdit) { quantityUnitConversion in
                NavigationStack {
                    MDQuantityUnitConversionFormView(quantityUnit: quantityUnit, existingQuantityUnitConversion: quantityUnitConversion)
                }
                .presentationSizing(.form)
            }
        #else
            .navigationDestination(
                for: MDQuantityUnitConversion.self,
                destination: { quantityUnitConversion in
                    MDQuantityUnitConversionFormView(quantityUnit: quantityUnit, existingQuantityUnitConversion: quantityUnitConversion)
                }
            )
        #endif
        .navigationTitle(existingQuantityUnit == nil ? "Create quantity unit" : "Edit quantity unit")
        .actionFailureAlert()
        .onChange(of: quantityUnit.name) {
            isNameCorrect = checkNameCorrect()
        }
        .task {
            await updateData()
            self.isNameCorrect = checkNameCorrect()
        }
        .refreshable {
            await updateData()
        }
        .toolbar(content: {
            if existingQuantityUnit == nil {
                ToolbarItem(
                    placement: .cancellationAction,
                    content: {
                        Button(
                            role: .cancel,
                            action: {
                                finishForm()
                            }
                        )
                        .keyboardShortcut(.cancelAction)
                    }
                )
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    role: .confirm,
                    action: {
                        Task {
                            await saveQuantityUnit()
                        }
                    }
                )
                .disabled(!isNameCorrect || isProcessing)
                .keyboardShortcut(.defaultAction)
            }
        })
        .alert(
            "Are you sure you want to remove this conversion?",
            isPresented: $showConversionDeleteAlert,
            actions: {
                Button("Cancel", role: .cancel) {}
                // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                Button("Delete") {
                    if let deleteID = conversionToDelete?.id {
                        Task {
                            await deleteQUConversion(toDelID: deleteID)
                        }
                    }
                }
            },
            message: {
                if let conversionToDelete = conversionToDelete {
                    Text(
                        "\(conversionToDelete.factor.formattedAmount) \(mdQuantityUnits.first(where: { $0.id == conversionToDelete.toQuID })?.name ?? "\(conversionToDelete.id)")"
                    )
                } else {
                    Text("Unknown error occured.")
                }
            }
        )
        .onChange(of: isSuccessful) {
            if isSuccessful == true {
                finishForm()
            }
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview("Create", traits: .previewData) {
    NavigationStack {
        MDQuantityUnitFormView()
    }
}

#Preview("Edit", traits: .previewData) {
    NavigationStack {
        MDQuantityUnitFormView(existingQuantityUnit: MDQuantityUnit(name: "Quantity unit", namePlural: "Quantity units"))
    }
}
