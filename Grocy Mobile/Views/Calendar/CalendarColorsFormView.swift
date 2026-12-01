//
//  CalendarColorsFormView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 30.11.26.
//

import SwiftData
import SwiftUI

/// "Configure colors" of the Grocy web calendar: one color per kind of event, stored in the user settings
/// (`calendar_color_…`), so the web app and the app use the same colors.
struct CalendarColorsFormView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.dismiss) private var dismiss
    @Environment(\.self) private var environment

    @Query private var userSettingsList: GrocyUserSettingsList
    @Query private var systemConfigList: [SystemConfig]

    @State private var colors: [CalendarEventKind: Color] = [:]
    @State private var isProcessing: Bool = false
    @State private var isSuccessful: Bool? = nil
    @State private var errorMessage: String? = nil

    private var kinds: [CalendarEventKind] {
        CalendarEventKind.allCases.filter { $0.isEnabled(in: systemConfigList.first) }
    }

    private func binding(for kind: CalendarEventKind) -> Binding<Color> {
        Binding(
            get: { colors[kind] ?? kind.color(in: userSettingsList.first) },
            set: { colors[kind] = $0 }
        )
    }

    private func save() async {
        isProcessing = true
        isSuccessful = nil
        do {
            for (kind, color) in colors {
                guard let hex = color.grocyHex(in: environment), hex != kind.colorSetting(in: userSettingsList.first)?.lowercased() else { continue }
                try await grocyVM.putUserSettingsEntry(settingKey: kind.colorSettingKey, content: GrocyUserSettingsString(value: hex))
            }
            GrocyLogger.info("Saving the calendar colors was successful.")
            grocyVM.timeStampsAdditionalObjects[.user_settings] = nil
            await grocyVM.requestData(additionalObjects: [.user_settings])
            isSuccessful = true
        } catch {
            GrocyLogger.error("Saving the calendar colors failed. \(error)")
            isSuccessful = false
            errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
        }
        isProcessing = false
    }

    var body: some View {
        Form {
            if isSuccessful == false, let errorMessage {
                ErrorMessageView(errorMessage: errorMessage)
            }
            Section {
                ForEach(kinds) { kind in
                    ColorPicker(selection: binding(for: kind), supportsOpacity: false) {
                        Label(kind.title, systemImage: kind.icon)
                            .foregroundStyle(.primary)
                    }
                }
            } footer: {
                Text("The colors are saved on the server, so the Grocy web calendar uses them too.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Configure colors")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    Task { await save() }
                } label: {
                    Label("Save", systemImage: isProcessing ? MySymbols.progress : MySymbols.save)
                        .symbolEffect(.variableColor.iterative, isActive: isProcessing)
                }
                .disabled(isProcessing || colors.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onChange(of: isSuccessful) {
            if isSuccessful == true {
                dismiss()
            }
        }
        .sensoryFeedback(.success, trigger: isSuccessful == true)
        .sensoryFeedback(.error, trigger: isSuccessful == false)
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        CalendarColorsFormView()
    }
}
