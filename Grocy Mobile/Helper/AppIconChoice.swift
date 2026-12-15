//
//  AppIconChoice.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 15.12.26.
//

import SwiftUI

/// The app icons people can choose in the settings: the current one, winter editions of it and earlier versions, for nostalgia.
/// Only iOS and iPadOS can change the app icon; the Mac has no alternate icons.
nonisolated enum AppIconChoice: String, CaseIterable, Identifiable {
    case current
    case snowy
    case christmas
    case version3
    case classic
    case notepad

    var id: String { rawValue }

    /// The icon's name in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`, or nil for the primary icon (`AppIcon`).
    var alternateIconName: String? {
        switch self {
        case .current: nil
        case .snowy: "AppIcon-Snowy"
        case .christmas: "AppIcon-Christmas"
        case .version3: "AppIcon-Version3"
        case .classic: "AppIcon-Classic"
        case .notepad: "AppIcon-Notepad"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .current: "Current"
        case .snowy: "Snowy"
        case .christmas: "Christmas"
        case .version3: "Version 3"
        case .classic: "Classic"
        case .notepad: "Notepad"
        }
    }

    /// The image in `AppIconPreviews.xcassets` that shows the icon in the picker.
    var previewImageName: String {
        switch self {
        case .current: "AppIconPreviewDefault"
        case .snowy: "AppIconPreviewSnowy"
        case .christmas: "AppIconPreviewChristmas"
        case .version3: "AppIconPreviewVersion3"
        case .classic: "AppIconPreviewClassic"
        case .notepad: "AppIconPreviewNotepad"
        }
    }

    /// The choice for the icon the system shows now (`UIApplication.alternateIconName`).
    init(alternateIconName: String?) {
        self = Self.allCases.first { $0.alternateIconName == alternateIconName } ?? .current
    }
}
