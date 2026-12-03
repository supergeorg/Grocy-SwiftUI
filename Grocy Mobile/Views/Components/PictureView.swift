//
//  PictureView.swift
//  Grocy Mobile (iOS)
//
//  Created by Georg Meissner on 28.08.23.
//

import ImageIO
import SwiftUI

enum PictureType: String {
    case productPictures = "productpictures"
    case userPictures = "userpictures"
    case recipePictures = "recipepictures"
}

struct PictureView: View {
    /// Optional: on the Mac, a table lays out its cells in views of their own, and after a sort a cell can miss the
    /// table's environment. Reading a missing required environment object crashes, so tables pass `viewModel` instead.
    @Environment(GrocyViewModel.self) private var environmentGrocyVM: GrocyViewModel?
    @Environment(\.displayScale) private var displayScale

    var pictureFileName: String
    var pictureType: PictureType
    /// The view model, for views whose environment may not have it (a table's cells).
    var viewModel: GrocyViewModel? = nil
    /// The longest side the picture is shown at, in points. The picture is decoded at that size, not at its full
    /// size, so rows and cards don't keep full-size pictures in memory. Larger pictures (a recipe's header) pass more.
    var maxPointSize: CGFloat = Sizes.pictureThumbnailMaxSize
    /// What VoiceOver reads, where the picture is the subject (a form). Without it, the picture is decorative.
    var accessibilityLabel: LocalizedStringKey? = nil

    private var grocyVM: GrocyViewModel? {
        viewModel ?? environmentGrocyVM
    }

    @State private var picture: CGImage? = nil

    private var maxPixelSize: Int {
        Int(maxPointSize * displayScale)
    }

    var body: some View {
        if let picture {
            Group {
                if let accessibilityLabel {
                    Image(picture, scale: displayScale, label: Text(accessibilityLabel))
                        .resizable()
                } else {
                    Image(decorative: picture, scale: displayScale)
                        .resizable()
                }
            }
            .aspectRatio(contentMode: .fit)
            .background(Color.white)
        } else {
            ProgressView()
                .task(id: "\(pictureFileName)-\(maxPixelSize)") {
                    await loadPicture()
                }
        }
    }

    private func loadPicture() async {
        let cacheKey = "\(pictureType.rawValue)/\(pictureFileName)@\(maxPixelSize)"
        if let cached = PictureCache.image(for: cacheKey) {
            picture = cached
            return
        }
        guard let grocyVM else {
            GrocyLogger.error("Getting the picture \(pictureFileName) failed: no view model.")
            return
        }
        do {
            guard let base64Encoded = pictureFileName.data(using: .utf8)?.base64EncodedString(options: Data.Base64EncodingOptions(rawValue: 0))
            else { return }
            let pictureData: Data?
            switch pictureType {
            case .productPictures:
                pictureData = try await grocyVM.getProductPicture(fileName: base64Encoded)
            case .userPictures:
                pictureData = try await grocyVM.getUserPicture(fileName: base64Encoded)
            case .recipePictures:
                pictureData = try await grocyVM.getRecipePicture(fileName: base64Encoded)
            }
            if let pictureData, let image = PictureCache.downsampledImage(from: pictureData, maxPixelSize: maxPixelSize) {
                PictureCache.store(image, for: cacheKey)
                picture = image
            }
        } catch {
            GrocyLogger.error("Getting product picture failed. \(error)")
        }
    }
}

/// Picture data the app already has (a picked picture, a userfield file), decoded once and at the size it's shown,
/// instead of on every update.
struct DownsampledImage: View {
    @Environment(\.displayScale) private var displayScale

    var data: Data
    var maxPointSize: CGFloat

    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
            } else {
                Color.clear
            }
        }
        .task(id: data) {
            image = PictureCache.downsampledImage(from: data, maxPixelSize: Int(maxPointSize * displayScale))
        }
    }
}

/// Decoded pictures, shared by all picture views, so scrolling back to a row doesn't decode its picture again.
/// The cache gives memory back when the system needs it.
enum PictureCache {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 300
        return cache
    }()

    static func image(for key: String) -> CGImage? {
        cache.object(forKey: key as NSString)
    }

    static func store(_ image: CGImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }

    /// Decodes the picture at most `maxPixelSize` pixels on its longest side, upright (EXIF orientation applied).
    static func downsampledImage(from data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }
}

#Preview(traits: .previewData) {
    PictureView(pictureFileName: "cookies.jpg", pictureType: .productPictures)
}
