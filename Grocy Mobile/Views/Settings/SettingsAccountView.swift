//
//  SettingsAccountView.swift
//  Grocy Mobile
//

import SwiftUI

/// The signed-in user and the server, with resetting the cache and logging out at the end,
/// like the account page of the system settings.
///
/// On the Mac it's a pane of the settings window, which can't push pages: its tabs are the window's toolbar,
/// and a pushed page puts its title and back button there too, so it looked like another tab, and going back
/// jumped to the first pane. There the user and the server information open in sheets instead.
struct SettingsAccountView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @State private var showLogoutConfirmation: Bool = false
    #if os(macOS)
        @State private var presentedDetail: SettingsNavigationItem? = nil
    #endif

    var body: some View {
        Form {
            Section {
                if let currentUser = grocyVM.currentUser {
                    detailRow(.userInfo) {
                        ListRowLabel("Logged in as user \(currentUser.displayName)", systemImage: MySymbols.user)
                    }
                }
                detailRow(.serverInfo) {
                    ListRowLabel("Information about Grocy Server", systemImage: MySymbols.info)
                }
            } footer: {
                if let server = grocyVM.serverDisplayName {
                    Text(verbatim: server)
                }
            }

            Section {
                Button {
                    Task { await grocyVM.resetCache() }
                } label: {
                    ListRowLabel("Reset cache", systemImage: MySymbols.delete)
                }
            } footer: {
                Text("Loads all data from the server again.")
            }

            Section {
                // The destructive role colors the button, instead of a hard-coded red label.
                Button(role: .destructive) {
                    showLogoutConfirmation = true
                } label: {
                    Label("Logout", systemImage: MySymbols.logout)
                }
                // On the button, not on the form: since iOS 26 the dialog grows out of the view it's attached to
                // (a popover on the iPad), so on the form it floated over the middle of the page instead of the button.
                // On the Mac it's a sheet on the settings window either way.
                .confirmationDialog("Logout", isPresented: $showLogoutConfirmation, titleVisibility: .visible) {
                    Button("Logout", role: .destructive) {
                        grocyVM.logout()
                    }
                } message: {
                    Text("The data saved on this device is deleted. You can log in again at any time.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Account")
        #if os(macOS)
            .sheet(item: $presentedDetail) { detail in
                NavigationStack {
                    Group {
                        switch detail {
                        case .userInfo:
                            GrocyUserInfoView(grocyUser: grocyVM.currentUser)
                        default:
                            GrocyInfoView(systemInfo: grocyVM.systemInfo)
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) {
                                presentedDetail = nil
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
                }
                .frame(minWidth: Sizes.macOSSheetMinWidth, minHeight: Sizes.macOSSheetMinHeight)
            }
        #endif
        .task {
            await grocyVM.requestData(additionalObjects: [.system_info, .current_user])
        }
    }

    /// A row that opens a page: pushed on iOS, in a sheet on the Mac.
    @ViewBuilder
    private func detailRow<RowLabel: View>(_ item: SettingsNavigationItem, @ViewBuilder label: () -> RowLabel) -> some View {
        #if os(macOS)
            LabeledContent {
                Button("Details") {
                    presentedDetail = item
                }
            } label: {
                label()
            }
        #else
            NavigationLink(value: item) {
                label()
            }
        #endif
    }
}

#if os(macOS)
    extension SettingsNavigationItem: Identifiable {
        var id: Self { self }
    }
#endif

#Preview(traits: .previewData) {
    NavigationStack {
        SettingsAccountView()
            .settingsDestinations()
    }
}
