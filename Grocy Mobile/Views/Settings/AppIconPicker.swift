//
//  AppIconPicker.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 15.12.26.
//

#if os(iOS)
    import SwiftUI
    import UIKit

    /// The app settings' choice of the app icon: the current icon or one of the earlier ones.
    struct AppIconPicker: View {
        @State private var selection = AppIconChoice(alternateIconName: UIApplication.shared.alternateIconName)
        @State private var errorMessage: String?

        var body: some View {
            if UIApplication.shared.supportsAlternateIcons {
                iconSection
            }
        }

        private var iconSection: some View {
            Section {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Spacing.large) {
                        ForEach(AppIconChoice.allCases) { choice in
                            iconButton(choice)
                        }
                    }
                    .padding(.vertical, Spacing.small)
                }
                .scrollIndicators(.hidden)
                if let errorMessage {
                    Label {
                        Text(errorMessage)
                    } icon: {
                        Image(systemName: MySymbols.error)
                            .foregroundStyle(Color(.GrocyColors.grocyRed))
                    }
                }
            } header: {
                Label("App icon", systemImage: MySymbols.appIcon)
            } footer: {
                Text("Winter editions of the current icon, and the earlier icons of Grocy Mobile for nostalgia.")
            }
            .sensoryFeedback(.selection, trigger: selection)
        }

        private func iconButton(_ choice: AppIconChoice) -> some View {
            Button {
                Task { await select(choice) }
            } label: {
                VStack(spacing: Spacing.xSmall) {
                    Image(choice.previewImageName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: Sizes.appIconPreview, height: Sizes.appIconPreview)
                        .clipShape(RoundedRectangle(cornerRadius: Sizes.appIconPreviewCornerRadius, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            if selection == choice {
                                Image(systemName: MySymbols.active)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .tint)
                                    .font(.title3)
                                    .offset(x: Spacing.xxSmall, y: Spacing.xxSmall)
                            }
                        }
                    Text(choice.title)
                        .font(.caption)
                        .foregroundStyle(selection == choice ? .primary : .secondary)
                }
                .frame(minWidth: Sizes.minimumHitTarget)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection == choice ? .isSelected : [])
        }

        private func select(_ choice: AppIconChoice) async {
            guard choice != selection, UIApplication.shared.supportsAlternateIcons else { return }
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateIconName)
                selection = choice
                errorMessage = nil
                GrocyLogger.info("Changing the app icon was successful.")
            } catch {
                GrocyLogger.error("Changing the app icon failed. \(error)")
                errorMessage = error.localizedDescription
            }
        }
    }

    #Preview(traits: .previewData) {
        NavigationStack {
            Form {
                AppIconPicker()
            }
            .formStyle(.grouped)
        }
    }
#endif
