//
//  Constants.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 29.01.21.
//

import Foundation

struct Constants {
    #if os(macOS)
        static let macOSMinWindowWidth: CGFloat = 500.0
        static let macOSStockEntriesMinWidth: CGFloat = 350.0
        /// Number fields next to a stepper; macOS text fields would otherwise take the whole row.
        static let macOSAmountFieldWidth: CGFloat = 90.0
        /// The cooking mode's window, large enough to read a step from a distance.
        static let macOSCookingMinWidth: CGFloat = 640.0
        static let macOSCookingMinHeight: CGFloat = 560.0
        static let macOSCookingWidth: CGFloat = 820.0
        static let macOSCookingHeight: CGFloat = 680.0
        /// Onboarding, login start and What's New, so the feature list and its buttons fit without scrolling.
        static let macOSIntroductionMinHeight: CGFloat = 620.0
    #endif
}

/// The app's spacing scale, for the few places the system doesn't provide one
/// (tight groups inside rows, chips and cards). Prefer the system default (omit the value) wherever it fits,
/// and use these steps instead of ad-hoc numbers otherwise, so spacing stays consistent.
enum Spacing {
    static let hairline: CGFloat = 2
    static let xxSmall: CGFloat = 4
    static let xSmall: CGFloat = 6
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xLarge: CGFloat = 20
}

/// Fixed sizes of elements whose size doesn't come from text (pictures, avatars, glass buttons, decorative bars).
enum Sizes {
    /// HIG minimum hit region for touch.
    static let minimumHitTarget: CGFloat = 44
    /// Height of the search field that floats above the keyboard while a search tab is searching (iOS 26).
    static let floatingSearchFieldHeight: CGFloat = 59
    static let productThumbnail: CGFloat = 75
    /// Picture of a product in a stock list row (scaled with Dynamic Type), smaller than the products list's.
    static let stockRowThumbnail: CGFloat = 44
    static let picturePreview: CGFloat = 300
    /// The longest side a picture in a row or card is decoded at (the widest gallery card).
    static let pictureThumbnailMaxSize: CGFloat = 320
    /// The longest side a large picture (a recipe's header, a product's picture in its form) is decoded at.
    static let pictureLargeMaxSize: CGFloat = 1200
    static let userfieldThumbnail: CGFloat = 32
    /// The product picture in the Mac's product form.
    static let productPictureThumbnail: CGFloat = 48
    /// Line width of the highlight around a row that a dragged file can be dropped on.
    static let dropTargetLineWidth: CGFloat = 2
    static let avatar: CGFloat = 40
    /// An app icon in the settings' icon picker, and its corner radius (the Home Screen's proportion).
    static let appIconPreview: CGFloat = 60
    static let appIconPreviewCornerRadius: CGFloat = 13.5
    /// The user picture in the user form.
    static let userPicture: CGFloat = 120
    /// The page the shopping list and recipe prints are laid out on before the print panel paginates them (A4, in points).
    static let printPageSize = CGSize(width: 595, height: 842)
    /// The margin around each printed page (half an inch).
    static let printPageMargin: CGFloat = 36
    /// Width of a leading row symbol column, so names line up although symbols differ in width (scaled with Dynamic Type).
    static let rowIconWidth: CGFloat = 30
    static let navigationLogoHeight: CGFloat = 28
    /// The Grocy logo above the iPhone sidebar's list (scaled with Dynamic Type).
    static let sidebarLogoHeight: CGFloat = 44
    static let toolbarDividerHeight: CGFloat = 20
    static let colorIndicatorHeight: CGFloat = 4
    /// The square every symbol of the preparation editor's formatting bar is laid out in, so its buttons are one size.
    static let formattingSymbol: CGFloat = 22
    static let preparationEditorMinHeight: CGFloat = 400
    /// Picture in a recipe list row (scaled with Dynamic Type).
    static let recipeThumbnail: CGFloat = 64
    /// Narrowest card of the recipe gallery; the gallery shows as many columns as fit, but at least two.
    static let recipeCardMinWidth: CGFloat = 160
    /// Width-to-height ratio of a recipe picture in the gallery.
    static let recipeCardPictureRatio: CGFloat = 4 / 3
    static let recipeCardCornerRadius: CGFloat = 16
    static let recipeThumbnailCornerRadius: CGFloat = 10
    /// Picture of a meal plan entry in the list (scaled with Dynamic Type).
    static let mealPlanThumbnail: CGFloat = 44
    /// Narrowest day column of the meal plan's week grid; narrower, the meal plan shows the days as a list.
    static let mealPlanDayMinWidth: CGFloat = 120
    /// The column with the section names in the meal plan's week grid.
    static let mealPlanSectionLabelWidth: CGFloat = 96
    static let mealPlanCardCornerRadius: CGFloat = 12
    /// The circle around today's date in the week grid's header (scaled with Dynamic Type).
    static let mealPlanDayBadge: CGFloat = 34
    /// A day of the calendar's month grid: narrow (iPhone, only dots for the events) and wide (titles of the events).
    static let calendarMonthDayHeight: CGFloat = 52
    static let calendarMonthDayWideHeight: CGFloat = 96
    /// Narrowest day of the month grid that shows the events' titles; narrower, it shows dots.
    static let calendarMonthDayTitlesMinWidth: CGFloat = 90
    /// The circle around a day's number in the month grid and the timeline's header (scaled with Dynamic Type).
    static let calendarDayBadge: CGFloat = 30
    /// An event's dot in a narrow day of the month grid.
    static let calendarEventDot: CGFloat = 6
    /// The column of the week numbers in the month grid.
    static let calendarWeekNumberWidth: CGFloat = 28
    /// One hour of the week and day timelines; an event without an end takes one hour, as in the Grocy web calendar.
    static let calendarHourHeight: CGFloat = 48
    /// The column of the hours at the leading edge of the timelines.
    static let calendarTimeColumnWidth: CGFloat = 48
    /// The colored edge of an event in the calendar.
    static let calendarEventBarWidth: CGFloat = 3
    static let calendarEventCornerRadius: CGFloat = 6
    /// The line of the current time in the timelines.
    static let calendarNowLineHeight: CGFloat = 2
    /// Height of the recipe picture above the details (iOS, smaller on low screens).
    static let recipeHeaderPictureMaxHeight: CGFloat = 320
    /// The recipe picture takes at most this share of the visible height, for example in iPhone landscape.
    static let recipeHeaderPictureViewportShare: CGFloat = 0.45
    static let popoverFormSize: CGFloat = 500
    /// The popover with the data that failed to load, on iPad and Mac.
    static let failedDataListWidth: CGFloat = 260
    static let failedDataListHeight: CGFloat = 300
    /// Height of the price history chart in the product overview.
    static let priceHistoryChartHeight: CGFloat = 200
    /// Widest line length of the cooking mode's pages, so long steps stay readable on iPad and Mac.
    static let cookingReadableWidth: CGFloat = 720
    /// Corner radius of the highlight behind an ingredient name in a cooking step.
    static let ingredientMarkCornerRadius: CGFloat = 6
    /// Diameter and line width of a cooking timer's progress ring.
    static let cookingTimerRing: CGFloat = 32
    static let cookingTimerRingLineWidth: CGFloat = 4
    /// Widest the time of a cooking timer gets in the compact Dynamic Island.
    static let cookingTimerCompactWidth: CGFloat = 56
    /// Widest the next timer's time gets in the cooking mode's Live Activity (Lock Screen and expanded Dynamic Island).
    static let cookingModeTimerWidth: CGFloat = 96
    /// Widest line length of the onboarding, login start and What's New screens, so the feature list stays compact on iPad and Mac.
    static let introductionReadableWidth: CGFloat = 520
    /// Width of the symbol column in an introduction feature row (scaled with Dynamic Type).
    static let introductionIconWidth: CGFloat = 44
    /// Height of the Grocy logo above the welcome title (scaled with Dynamic Type).
    static let introductionLogoHeight: CGFloat = 48
    #if os(macOS)
        /// A pane of the settings window: wide enough for a grouped form with a picker, and for the panes in the window's toolbar.
        static let macOSSettingsWidth: CGFloat = 650
        static let macOSSettingsHeight: CGFloat = 520
        /// The first size of the app log's and the About window.
        static let macOSAuxiliaryWindowWidth: CGFloat = 620
        static let macOSAuxiliaryWindowHeight: CGFloat = 560
        /// The first and the smallest size of a product's window (`AppWindow.product`).
        static let macOSProductWindowWidth: CGFloat = 900
        static let macOSProductWindowHeight: CGFloat = 640
        static let macOSProductWindowMinWidth: CGFloat = 480
        static let macOSProductWindowMinHeight: CGFloat = 400
        /// The first and the smallest size of a journal window (`AppWindow.journal`).
        static let macOSJournalWindowWidth: CGFloat = 900
        static let macOSJournalWindowHeight: CGFloat = 640
        static let macOSJournalWindowMinWidth: CGFloat = 480
        static let macOSJournalWindowMinHeight: CGFloat = 400
        /// The first column of a table (the product, chore, task, …), wide enough for most names.
        static let macOSTableNameColumnMinWidth: CGFloat = 150
        static let macOSTableNameColumnIdealWidth: CGFloat = 240
        /// A table's column of a date and its relative date.
        static let macOSTableDateColumnIdealWidth: CGFloat = 170
        /// A table's column of a checkbox, like the shopping list table's done column.
        static let macOSTableCheckboxColumnWidth: CGFloat = 40
        /// A product picture in a table, like Grocy web's (which fits it in 64 px).
        static let macOSTablePicture: CGFloat = 32
        /// The stock table's status column, wide enough for the longest status capsule.
        static let macOSStockTableStatusColumnMinWidth: CGFloat = 130
        /// The stock table's amount column: the amount, the opened and aggregated amounts and the shopping list icon.
        static let macOSStockTableAmountColumnIdealWidth: CGFloat = 220
        /// The smallest sheet that shows a list (`listSheetSize()`). A Mac sheet takes its content's size, and a list has
        /// none of its own, so without it a journal's sheet shrinks to its toolbar.
        static let macOSSheetMinWidth: CGFloat = 560
        static let macOSSheetMinHeight: CGFloat = 480
        /// The smallest filter sheet (`filterSheetSize()`): a few pickers.
        static let macOSFilterSheetMinWidth: CGFloat = 420
        static let macOSFilterSheetMinHeight: CGFloat = 320
    #endif
}
