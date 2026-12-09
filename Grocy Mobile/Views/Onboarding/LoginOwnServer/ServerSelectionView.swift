//
//  ServerSelectionView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.25.
//

import SwiftData
import SwiftUI

struct ServerSelectionView: View {
    @Environment(\.profileModelContext) private var profileModelContext
    @State private var showAddServer: Bool = false
    /// The form for a new object zooms out of the create button.
    @Namespace private var addTransition
    @State private var serverProfiles: [ServerProfile] = []
    /// The profiles waiting for the confirmation to delete them (their login is removed on every device).
    @State private var profilesToDelete: [ServerProfile] = []

    @AppStorage("selectedServerProfileID") private var selectedServerProfileID: UUID?
    @AppStorage("localizationKey") var localizationKey: String = "en"

    private func fetchServerProfiles() {
        guard let modelContext = profileModelContext else { return }
        let descriptor = FetchDescriptor<ServerProfile>(sortBy: [SortDescriptor(\.id, order: .forward)])
        serverProfiles = (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Without a server there is no server language, so the app is in English until the login sets it again.
    /// A language the user chose is kept.
    private func resetLanguageIfFollowingServer() {
        guard AppLanguage.followsServer(), localizationKey != "en" else { return }
        localizationKey = "en"
        WidgetSharedStore.saveLocalization("en")
    }

    var selectedServerProfile: ServerProfile? {
        guard let selectedServerProfileID = selectedServerProfileID else { return nil }
        return serverProfiles.first(where: { $0.id == selectedServerProfileID })
    }

    var body: some View {
        List {
            ForEach(serverProfiles, id: \.id) { serverProfile in
                Button(
                    action: {
                        selectedServerProfileID = serverProfile.id
                    },
                    label: {
                        ServerProfileRowView(profile: serverProfile)
                    }
                )
                .foregroundStyle(.primary)
                .contextMenu(menuItems: {
                    contextMenuContent(for: serverProfile)
                })
            }
            .onDelete { offsets in
                profilesToDelete = offsets.map { serverProfiles[$0] }
            }
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: Binding(get: { !profilesToDelete.isEmpty }, set: { if !$0 { profilesToDelete = [] } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteProfiles(profilesToDelete)
                profilesToDelete = []
            }
            Button("Cancel", role: .cancel) {
                profilesToDelete = []
            }
        } message: {
            Text("The server's login is removed from all your devices.")
        }
        .overlay {
            if serverProfiles.isEmpty {
                ContentUnavailableView {
                    Label("No servers", systemImage: MySymbols.ownServer)
                } description: {
                    Text("No server added yet. Please add one.")
                } actions: {
                    Button("Add server") {
                        showAddServer = true
                    }
                }
            }
        }
        .navigationTitle("Own server")
        .onAppear {
            fetchServerProfiles()
            resetLanguageIfFollowingServer()
            if serverProfiles.isEmpty {
                showAddServer.toggle()
            }
        }
        .toolbar(content: {
            ToolbarItem(
                placement: .primaryAction,
                content: {
                    Button(
                        action: {
                            showAddServer.toggle()
                        },
                        label: {
                            Label("Add server", systemImage: MySymbols.new)
                                .macHelp("Add server")
                        }
                    )
                }
            )
            #if os(iOS)
                .matchedTransitionSource(id: ZoomTransitionID.add, in: addTransition)
            #endif
        })
        .safeAreaBar(
            edge: .bottom,
            content: {
                if selectedServerProfile != nil {
                    NavigationLink(
                        value: LoginDestination(type: .ownServer),
                        label: {
                            Label("Login", systemImage: MySymbols.login)
                                .font(.title2)
                                .frame(maxWidth: .infinity)
                        }
                    )
                    // System glass style: handles pressed and disabled states and keeps the label legible.
                    .buttonStyle(.glassProminent)
                    .tint(Color(.GrocyColors.grocyGreen))
                    .controlSize(.large)
                    // Keep the system side margin; the full-width label would otherwise touch the screen edges.
                    .padding(.horizontal)
                }
            }
        )
        #if os(iOS)
            .sheet(
                isPresented: $showAddServer,
                onDismiss: {
                    fetchServerProfiles()
                },
                content: {
                    NavigationStack {
                        ServerProfileFormView()
                    }
                    .navigationTransition(.zoom(sourceID: ZoomTransitionID.add, in: addTransition))
                    .environment(\.profileModelContext, profileModelContext)
                }
            )
        #else
            .sheet(
                isPresented: $showAddServer,
                onDismiss: {
                    fetchServerProfiles()
                },
                content: {
                    ServerProfileFormView()
                        .environment(\.profileModelContext, profileModelContext)
                }
            )
        #endif
    }

    private var deleteDialogTitle: Text {
        if profilesToDelete.count == 1, let profile = profilesToDelete.first {
            let name = profile.name.isEmpty ? profile.grocyServerURL : profile.name
            return Text("Delete server \"\(name)\"?")
        }
        return Text("Delete \(profilesToDelete.count) servers?")
    }

    private func deleteProfiles(_ profiles: [ServerProfile]) {
        for profile in profiles {
            if profile.id == selectedServerProfileID {
                selectedServerProfileID = nil
            }
            profileModelContext?.delete(profile)
        }
        do {
            try profileModelContext?.save()
        } catch {
            GrocyLogger.error("Deleting server profile failed. \(error)")
        }
        // Refresh, so the list (and its empty state after the last server) shows the deletion.
        fetchServerProfiles()
    }

    @ViewBuilder
    private func contextMenuContent(for profile: ServerProfile) -> some View {
        NavigationLink(
            value: profile,
            label: {
                Label("Edit", systemImage: MySymbols.edit)
            }
        )
        Button(
            action: {
                duplicateProfile(profile)
            },
            label: {
                Label("Copy", systemImage: MySymbols.duplicate)
            }
        )
        // Also the way to delete on the Mac, which has no swipe.
        Button(role: .destructive) {
            profilesToDelete = [profile]
        } label: {
            Label("Delete", systemImage: MySymbols.delete)
        }
    }

    private func duplicateProfile(_ profile: ServerProfile) {
        var resource = LocalizedStringResource("Copy of \(profile.name)")
        resource.locale = Locale(identifier: localizationKey)
        let newServerProfile = ServerProfile(
            name: String(localized: resource),
            grocyServerURL: profile.grocyServerURL,
            grocyAPIKey: profile.grocyAPIKey,
            useHassIngress: profile.useHassIngress,
            hassToken: profile.hassToken,
            customHeaders: profile.customHeaders ?? [],
        )
        profileModelContext?.insert(newServerProfile)
        _ = try? profileModelContext?.save()
        fetchServerProfiles()
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        ServerSelectionView()
    }
}
