//
//  SettingsAppView.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 10.06.22.
//

import SwiftData
import SwiftUI

struct SettingsAppView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @AppStorage("quickScanActionAfterAdd") private var quickScanActionAfterAdd: Bool = false
    @AppStorage("autoReload") private var autoReload: Bool = false
    @AppStorage("autoReloadInterval") private var autoReloadInterval: Int = 0
    @AppStorage("isDemoModus") var isDemoModus: Bool = true
    @AppStorage("localizationKey") var localizationKey: String = "en"
    @AppStorage(AppLanguage.followsServerStorageKey) private var followsServerLanguage: Bool = AppLanguage.followsServer()
    @AppStorage("timeoutInterval") var timeoutInterval: Double = 60.0
    @AppStorage("useAppleIntelligence") var useAppleIntelligence: Bool = true

    #if os(iOS)
        @AppStorage(PhoneNavigationStyle.storageKey) var phoneNavigationStyle: PhoneNavigationStyle = .smart
        @AppStorage("iPadTabNavigation") var iPadTabNavigation: Bool = false
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    let refreshIntervals: [Int] = [3, 5, 10, 30, 60, 300]

    /// The language picker's selection: "Server language" while the language follows the server, else the chosen one.
    private var languageSelection: Binding<String> {
        Binding(
            get: { followsServerLanguage ? AppLanguage.serverTag : localizationKey },
            set: { selection in
                if selection == AppLanguage.serverTag {
                    followsServerLanguage = true
                    grocyVM.applyServerLanguage()
                } else {
                    followsServerLanguage = false
                    localizationKey = selection
                }
            }
        )
    }

    /// "Server language", with the server's language once the config is loaded.
    private var serverLanguageTitle: LocalizedStringKey {
        if let serverLocale = grocyVM.systemConfig?.locale, !serverLocale.isEmpty {
            let tag = AppLanguage.tag(forGrocyLocale: serverLocale)
            let name = Locale(identifier: localizationKey).localizedString(forIdentifier: tag) ?? tag
            return "Server language (\(name))"
        }
        return "Server language"
    }

    var body: some View {
        Form {
            Picker(
                selection: languageSelection,
                label: Label("App language", systemImage: MySymbols.language).foregroundStyle(.primary),
                content: {
                    Text(serverLanguageTitle).tag(AppLanguage.serverTag)
                    ForEach(AppLanguage.all, id: \.tag) { language in
                        Text(verbatim: language.name).tag(language.tag)
                    }
                }
            )
            MyDoubleStepper(
                amount: $timeoutInterval,
                description: "Server timeout interval",
                minAmount: 1.0,
                maxAmount: 1000.0,
                amountStep: 1.0,
                amountName: "s",
                systemImage: MySymbols.timeout
            )
            .onChange(of: timeoutInterval) {
                grocyVM.setTimeout(timeoutInterval)
            }
            #if os(iOS)
                NavigationLink(
                    destination: CodeTypeSelectionView(),
                    label: {
                        Label("Barcode settings", systemImage: MySymbols.barcodeScan)
                            .foregroundStyle(.primary)
                    }
                )

                if PhoneNavigationStyle.applies(in: horizontalSizeClass) {
                    Picker(selection: $phoneNavigationStyle) {
                        ForEach(PhoneNavigationStyle.allCases) { style in
                            Label(style.title, systemImage: style.icon)
                                .tag(style)
                        }
                    } label: {
                        Label("iPhone navigation", systemImage: MySymbols.iPhoneTabNavigation)
                            .foregroundStyle(.primary)
                    }
                    if phoneNavigationStyle == .tabs {
                        // Value-based, so the editor stays open when the tab bar is rebuilt after a change.
                        NavigationLink(value: SettingsNavigationItem.phoneTabs) {
                            Label("Tabs", systemImage: MySymbols.chooseTabs)
                                .foregroundStyle(.primary)
                        }
                    }
                } else {
                    MyToggle(isOn: $iPadTabNavigation, description: "iPad: Tab navigation", icon: MySymbols.iPadTabNavigation)
                }
            #endif
            #if os(iOS)
                if PhoneNavigationStyle.applies(in: horizontalSizeClass) {
                    Section {
                        DueKindToggles()
                    } header: {
                        Text("Next up")
                    } footer: {
                        Text("What the calendar shows next up.")
                    }
                }
            #else
                // The calendar is in the Mac's sidebar; what it shows next up is set here like on the iPhone.
                Section {
                    DueKindToggles()
                } header: {
                    Text("Next up")
                } footer: {
                    Text("What the calendar shows next up.")
                }
            #endif
            #if os(iOS)
                Section("\(Text("Quick Scan")) \(Text("Settings"))") {
                    MyToggle(isOn: $quickScanActionAfterAdd, description: "Do selected action after assigning a barcode", icon: MySymbols.barcodeScan)
                }
            #endif
            Section("Data fetching settings") {
                MyToggle(isOn: $autoReload, description: "Auto reload on external changes", icon: MySymbols.reload)
                    // Apply the change right away, not only after the next launch (#112).
                    .onChange(of: autoReload) {
                        if grocyVM.isLoggedIn { grocyVM.setUpdateTimer() }
                    }
                    .onChange(of: autoReloadInterval) {
                        if grocyVM.isLoggedIn { grocyVM.setUpdateTimer() }
                    }
                if autoReload {
                    Picker(
                        selection: $autoReloadInterval,
                        content: {
                            Text("").tag(0)
                            ForEach(
                                refreshIntervals,
                                id: \.self,
                                content: { interval in
                                    if !isDemoModus {
                                        Text("\(interval.formatted())s").tag(interval)
                                    } else {
                                        // Add factor to reduce server load on demo servers
                                        Text("\((interval * 2).formatted())s").tag(interval * 2)
                                    }
                                }
                            )
                        },
                        label: {
                            Label("Reload interval", systemImage: MySymbols.timedRefresh)
                                .foregroundStyle(.primary)
                        }
                    )
                }
            }
            if AppleIntelligenceStatus.isAppleIntelligenceAvailable {
                Section("Apple Intelligence") {
                    MyToggle(isOn: $useAppleIntelligence, description: "Apple Intelligence", icon: MySymbols.appleIntelligence)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("General")
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        SettingsAppView()
    }
}
