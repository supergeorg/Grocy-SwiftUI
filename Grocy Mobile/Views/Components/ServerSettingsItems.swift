//
//  ServerSettingsItems.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 29.04.22.
//

import SwiftData
import SwiftUI

struct ServerSettingsToggle: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.reportActionFailure) private var reportActionFailure

    @State private var isOn: Bool = false

    @State private var isFirstShown: Bool = true
    /// The value the server has, so loading it isn't written back and a failed change can be undone.
    @State private var savedValue: Bool?

    let settingKey: String
    let description: LocalizedStringKey
    var descriptionInfo: LocalizedStringKey? = nil
    var icon: String? = nil

    var toggleFeedback: Binding<Bool>? = nil

    func getSetting() async {
        do {
            let userSettingsResult: GrocyUserSettingsBool = try await grocyVM.getUserSettingsEntry(settingKey: settingKey)
            self.isOn = userSettingsResult.value
            toggleFeedback?.wrappedValue = userSettingsResult.value
            savedValue = isOn
            // Only a loaded value can be changed: the default isn't what the server has.
            self.isFirstShown = false
        } catch {
            GrocyLogger.error("Data request failed for getting the user settings entry. Message: \("\(error)")")
        }
    }

    func putSetting() async {
        do {
            try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: GrocyUserSettingsBool(value: isOn))
            savedValue = isOn
            await getSetting()
        } catch {
            GrocyLogger.error("Failed to put setting key \(settingKey). Message: \("\(error)")")
            // The server keeps the old value, so the control shows it again.
            isOn = savedValue ?? isOn
            reportActionFailure("Couldn't save the change", error)
        }
    }

    var body: some View {
        MyToggle(isOn: $isOn, description: description, descriptionInfo: descriptionInfo, icon: icon)
            .task {
                if isFirstShown {
                    await getSetting()
                }
            }
            .disabled(isFirstShown)
            .onChange(of: isOn) {
                if !self.isFirstShown && isOn != savedValue {
                    Task {
                        await putSetting()
                    }
                }
            }
    }
}

struct ServerSettingsIntStepper: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.reportActionFailure) private var reportActionFailure

    @State private var value: Int = 0

    @State private var isFirstShown: Bool = true
    /// The value the server has, so loading it isn't written back and a failed change can be undone.
    @State private var savedValue: Int?

    let settingKey: String
    let description: LocalizedStringKey
    var descriptionInfo: LocalizedStringKey? = nil
    var icon: String? = nil

    func getSetting() async {
        do {
            let userSettingsResult: GrocyUserSettingsInt = try await grocyVM.getUserSettingsEntry(settingKey: settingKey)
            self.value = userSettingsResult.value ?? 0
            savedValue = value
            // Only a loaded value can be changed: the default isn't what the server has.
            self.isFirstShown = false
        } catch {
            GrocyLogger.error("Data request failed for getting the user settings entry. Message: \("\(error)")")
        }
    }

    func putSetting() async {
        do {
            try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: GrocyUserSettingsInt(value: value))
            savedValue = value
        } catch {
            GrocyLogger.error("Failed to put setting key \(settingKey). Message: \("\(error)")")
            // The server keeps the old value, so the control shows it again.
            value = savedValue ?? value
            reportActionFailure("Couldn't save the change", error)
        }
    }

    var body: some View {
        MyIntStepper(amount: $value, description: description, helpText: descriptionInfo, systemImage: icon)
            .task {
                if isFirstShown {
                    await getSetting()
                }
            }
            .disabled(isFirstShown)
            .onChange(of: value) {
                if !self.isFirstShown && value != savedValue {
                    Task {
                        await putSetting()
                    }
                }
            }
    }
}

struct ServerSettingsDoubleStepper: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.reportActionFailure) private var reportActionFailure

    @State private var value: Double = 0

    @State private var isFirstShown: Bool = true
    /// The value the server has, so loading it isn't written back and a failed change can be undone.
    @State private var savedValue: Double?

    let settingKey: String
    let description: LocalizedStringKey
    var descriptionInfo: LocalizedStringKey? = nil
    var icon: String? = nil

    func getSetting() async {
        do {
            let userSettingsResult: GrocyUserSettingsDouble = try await grocyVM.getUserSettingsEntry(settingKey: settingKey)
            self.value = userSettingsResult.value ?? 0.0
            savedValue = value
            // Only a loaded value can be changed: the default isn't what the server has.
            self.isFirstShown = false
        } catch {
            GrocyLogger.error("Data request failed for getting the user settings entry. Message: \("\(error)")")
        }
    }

    func putSetting() async {
        do {
            try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: GrocyUserSettingsDouble(value: value))
            savedValue = value
        } catch {
            GrocyLogger.error("Failed to put setting key \(settingKey). Message: \("\(error)")")
            // The server keeps the old value, so the control shows it again.
            value = savedValue ?? value
            reportActionFailure("Couldn't save the change", error)
        }
    }

    var body: some View {
        MyDoubleStepper(amount: $value, description: description, descriptionInfo: descriptionInfo, systemImage: icon)
            .task {
                if isFirstShown {
                    await getSetting()
                }
            }
            .disabled(isFirstShown)
            .onChange(of: value) {
                if !self.isFirstShown && value != savedValue {
                    Task {
                        await putSetting()
                    }
                }
            }
    }
}

struct ServerSettingsObjectPicker: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.reportActionFailure) private var reportActionFailure

    @Query(sort: \MDLocation.name, order: .forward) var mdLocations: MDLocations
    @Query(sort: \MDProductGroup.id, order: .forward) var mdProductGroups: MDProductGroups
    @Query(sort: \MDQuantityUnit.id, order: .forward) var mdQuantityUnits: MDQuantityUnits
    @Query(sort: \ShoppingListDescription.id, order: .forward) var shoppingListDescriptions: ShoppingListDescriptions

    @State private var objectID: Int? = -1
    @State private var isFirstShown: Bool = true
    /// The value the server has, so loading it isn't written back and a failed change can be undone.
    @State private var savedValue: Int?

    enum Objects {
        case location, productGroup, quantityUnit, shoppingLists
    }

    let settingKey: String
    let description: LocalizedStringKey
    var icon: String? = nil
    let objects: Objects

    func getSetting() async {
        do {
            let userSettingsResult: GrocyUserSettingsInt = try await grocyVM.getUserSettingsEntry(settingKey: settingKey)
            if userSettingsResult.value == 0 {
                self.objectID = nil
            } else {
                self.objectID = userSettingsResult.value
            }
            savedValue = objectID
            // Only a loaded value can be changed: the default isn't what the server has.
            self.isFirstShown = false
        } catch {
            GrocyLogger.error("Data request failed for getting the user settings entry. Message: \("\(error)")")
        }
    }

    func putSetting() async {
        do {
            try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: GrocyUserSettingsInt(value: objectID))
            savedValue = objectID
        } catch {
            GrocyLogger.error("Failed to put setting key \(settingKey). Message: \("\(error)")")
            // The server keeps the old value, so the control shows it again.
            objectID = savedValue
            reportActionFailure("Couldn't save the change", error)
        }
    }

    var body: some View {
        Picker(
            selection: $objectID,
            content: {
                Text("").tag(-1 as Int?)
                Group {
                    switch objects {
                    case .location:
                        ForEach(mdLocations.filter({ $0.active }), id: \.id) { location in
                            Text(location.name).tag(location.id as Int?)
                        }
                    case .productGroup:
                        ForEach(mdProductGroups.filter({ $0.active }), id: \.id) { productGroup in
                            Text(productGroup.name).tag(productGroup.id as Int?)
                        }
                    case .quantityUnit:
                        ForEach(mdQuantityUnits.filter({ $0.active }), id: \.id) { quantityUnit in
                            Text(quantityUnit.name).tag(quantityUnit.id as Int?)
                        }
                    case .shoppingLists:
                        ForEach(shoppingListDescriptions, id: \.id) { shoppingList in
                            Text(shoppingList.name).tag(shoppingList.id as Int?)
                        }
                    }
                }
            },
            label: {
                if let icon = icon {
                    Label(description, systemImage: icon)
                        .foregroundStyle(.primary)
                } else {
                    Text(description)
                }
            }
        )
        .task {
            if isFirstShown {
                await getSetting()
            }
        }
        .disabled(isFirstShown)
        .onChange(of: objectID) {
            if !self.isFirstShown && objectID != savedValue {
                Task {
                    await putSetting()
                }
            }
        }
    }
}

/// A picker for a due date type setting (1 = best before date, 2 = expiration date), like the product form's.
struct ServerSettingsDueTypePicker: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.reportActionFailure) private var reportActionFailure

    @State private var dueType: DueType = .bestBefore

    @State private var isFirstShown: Bool = true
    /// The value the server has, so loading it isn't written back and a failed change can be undone.
    @State private var savedValue: DueType?

    let settingKey: String
    let description: LocalizedStringKey
    var icon: String? = nil

    func getSetting() async {
        do {
            let userSettingsResult: GrocyUserSettingsInt = try await grocyVM.getUserSettingsEntry(settingKey: settingKey)
            self.dueType = userSettingsResult.value.flatMap(DueType.init(rawValue:)) ?? .bestBefore
            savedValue = dueType
            // Only a loaded value can be changed: the default isn't what the server has.
            self.isFirstShown = false
        } catch {
            GrocyLogger.error("Data request failed for getting the user settings entry. Message: \("\(error)")")
        }
    }

    func putSetting() async {
        do {
            try await grocyVM.putUserSettingsEntry(settingKey: settingKey, content: GrocyUserSettingsInt(value: dueType.rawValue))
            savedValue = dueType
        } catch {
            GrocyLogger.error("Failed to put setting key \(settingKey). Message: \("\(error)")")
            // The server keeps the old value, so the control shows it again.
            dueType = savedValue ?? dueType
            reportActionFailure("Couldn't save the change", error)
        }
    }

    var body: some View {
        Picker(
            selection: $dueType,
            content: {
                Text("Best before date").tag(DueType.bestBefore)
                Text("Expiration date").tag(DueType.expires)
            },
            label: {
                if let icon {
                    Label(description, systemImage: icon)
                        .foregroundStyle(.primary)
                } else {
                    Text(description)
                }
            }
        )
        .task {
            if isFirstShown {
                await getSetting()
            }
        }
        .disabled(isFirstShown)
        .onChange(of: dueType) {
            if !self.isFirstShown && dueType != savedValue {
                Task {
                    await putSetting()
                }
            }
        }
    }
}
