//
//  ServerProfileRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 17.11.25.
//

import SwiftUI

struct ServerProfileRowView: View {
    @AppStorage("selectedServerProfileID") private var selectedServerProfileID: UUID?

    let profile: ServerProfile

    @Environment(\.displayScale) private var displayScale
    /// Decoded once (and at the avatar's size), not on every update of the row.
    @State private var picture: CGImage?

    var isActive: Bool {
        return profile.id == selectedServerProfileID
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                HStack {
                    Text(profile.name.isEmpty ? profile.grocyServerURL : profile.name)
                        .font(profile.name.isEmpty ? .title2 : .largeTitle)
                    if profile.useHassIngress {
                        Image(systemName: MySymbols.homeAssistant)
                            .accessibilityLabel(Text(verbatim: "Home Assistant"))
                            .foregroundStyle(.tint)
                    }
                }
                if !profile.userName.isEmpty || !profile.displayName.isEmpty || profile.profilePicture != nil {
                    HStack(alignment: .center) {
                        if let picture {
                            Image(decorative: picture, scale: displayScale)
                                .resizable()
                                .scaledToFill()
                                .frame(width: Sizes.avatar, height: Sizes.avatar)
                                .clipShape(.circle)
                        }
                        Text(profile.displayName)
                            .font(.subheadline)
                        Text(profile.userName)
                            .font(.caption)
                            .italic()
                    }
                }
                if !profile.name.isEmpty {
                    Text(profile.grocyServerURL)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isActive ? .green : .primary)
                // The row says whether it's the active profile.
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .task(id: profile.profilePicture) {
            picture = profile.profilePicture.flatMap { PictureCache.downsampledImage(from: $0, maxPixelSize: Int(Sizes.avatar * displayScale)) }
        }
    }
}

#Preview {
    let selectedProfile = ServerProfile(name: "My profile", grocyServerURL: "http://homeserver.local:8123", userName: "username", displayName: "Display Name")
    let defaults = UserDefaults(suiteName: "Preview")!
    defaults.set(selectedProfile.id.uuidString, forKey: "selectedServerProfileID")

    return Form {
        ServerProfileRowView(profile: ServerProfile(name: "", grocyServerURL: "http://homeserver.local:8123"))
        ServerProfileRowView(profile: ServerProfile(name: "Demo profile", grocyServerURL: "http://homeserver.local:8123"))
        ServerProfileRowView(profile: ServerProfile(name: "Home Assistant", grocyServerURL: "http://homeassistant.local:8123", useHassIngress: true))
        ServerProfileRowView(profile: selectedProfile)
    }
    .defaultAppStorage(defaults)
}
