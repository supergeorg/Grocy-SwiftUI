//
//  UserAvatarView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 25.11.26.
//

import SwiftUI

/// A user's picture in a circle, or a person symbol when the user has none (or it can't be loaded).
struct UserAvatarView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @Environment(\.displayScale) private var displayScale

    var pictureFileName: String?
    var size: CGFloat = Sizes.avatar

    /// Decoded once when loaded, not on every update of the row.
    @State private var picture: CGImage?

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: displayScale)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: MySymbols.user)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
        .task(id: pictureFileName) {
            await loadPicture()
        }
    }

    private func loadPicture() async {
        guard let pictureFileName, !pictureFileName.isEmpty else {
            picture = nil
            return
        }
        do {
            // One size for all avatars (the view model caches a picture by its name), twice the largest for Retina screens.
            let pictureData = try await grocyVM.getPicture(
                .userPictures,
                fileName: Data(pictureFileName.utf8).base64EncodedString(),
                bestFitWidth: Int(Sizes.userPicture) * 2
            )
            picture = pictureData.flatMap { PictureCache.downsampledImage(from: $0, maxPixelSize: Int(size * displayScale)) }
        } catch {
            if !isCancellation(error) {
                GrocyLogger.warning("Loading the picture of a user failed. \(error)")
            }
        }
    }
}

#Preview(traits: .previewData) {
    HStack {
        UserAvatarView(pictureFileName: nil)
        UserAvatarView(pictureFileName: nil, size: Sizes.userPicture)
    }
}
