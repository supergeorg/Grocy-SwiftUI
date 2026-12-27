# AGENTS.md

Guidance for AI coding agents working on **Grocy Mobile**. It covers the project's structure, its architecture, and the conventions to follow.

## Project Overview

Grocy Mobile is a native SwiftUI client for [Grocy](https://grocy.info), a self-hosted app for managing groceries and the household. The app can't run without a server. It talks to a Grocy instance (versions 4.7.1, 4.8.0 and 4.8.1, see `GrocyAPP.supportedVersions`; features Grocy 4.8.0 introduced are checked with `GrocyViewModel.serverSupports(_:)` and `GrocyAPP.ServerFeature`) over Grocy's REST API, or to one of the public demo servers. It can also reach Grocy through a Home Assistant Ingress.

- **Platforms:** iOS / iPadOS 26.6+ and macOS 26.6+ (Tahoe), built from one multiplatform target, and watchOS 26.6+. All targets share these deployment targets (`IPHONEOS_`/`MACOSX_`/`WATCHOS_`/`XROS_DEPLOYMENT_TARGET = 26.6`; kept at the newest minor version of the 26 releases that Xcode offers). visionOS is listed in `SUPPORTED_PLATFORMS` but isn't a focus.
- **Design language:** Liquid Glass (`.glassEffect(...)`, system toolbars, `ContentUnavailableView`). There's no fallback for older OS versions, and none should be added.
- **Language / toolchain:** Swift 6, latest Xcode (at least Xcode 27: the project file is `Grocy Mobile.xcodeproj/project.xcproj`, Xcode's JSON project format, which older versions can't open). The app target uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_STRICT_CONCURRENCY = complete`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`, and `SWIFT_STRICT_MEMORY_SAFETY = YES`.
- **Bundle IDs:** `georgappdev.Grocy` (app), `georgappdev.Grocy.Grocy-Widget` (widget), `georgappdev.Grocy.watchkitapp` (Watch app). App Group: `group.georgappdev.Grocy`. iCloud container: `iCloud.georgappdev.Grocy`.
- **Version:** `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in the project (currently 4.1.0). The app, widget and Watch app must have the same version and build, or App Store Connect rejects the upload. Release notes go in `Changelogs/Changelog_<version>.md`, in English and German (the App Store's "What's New", at most 4,000 characters per language), with the highlights in `WhatsNew.releases`. A major release also gets a complete list of changes in `Changelogs/Changelog_<version>_Detailed.md` (see `Changelog_4.0.0_Detailed.md`).
- **Privacy manifests:** `PrivacyInfo.xcprivacy` in `Grocy Mobile/`, `Grocy Widget/` and `Grocy Watch Watch App/`. They declare no tracking and no collected data, and the UserDefaults reasons (`CA92.1`, and `1C8F.1` for the App Group). Update them when a target starts using another required-reason API (file timestamps, disk space, system boot time, active keyboards) or sends data off the device.
- **Dependencies (SPM):** `InfomaniakRichHTMLEditor` (`swift-rich-html-editor`, up to next major from 3.3.1), used for editing recipe preparation HTML. Prefer Apple frameworks over adding new packages.

## Repository Layout

```
Grocy Mobile/                 App target (file-system synchronized group, so new files are added automatically)
  Grocy_MobileApp.swift       @main entry: ModelContainers, GrocyViewModel, deep links, scenes
  Localizable.xcstrings       String Catalog (source language: en, 31 locales)
  InfoPlist.xcstrings         Permission prompts (NS…UsageDescription), translated like Localizable
  AppShortcuts.xcstrings      Siri phrases of `GrocyAppShortcuts` (placeholders `${applicationName}`, `${product}`)
  IngredientUnits.xcstrings   Spellings of units in recipe ingredient lines per language (`IngredientUnitSpellings`, recipe import)
  AppIcon.icon, AppIcon-*.icon  Icon Composer app icons: the primary icon and the alternate icons (see App icons below)
  AppIconPreviews.xcassets    Pictures of the icons for the icon picker
  Model/                      API client, view model, SwiftData @Model types, sync
    GrocyAPI.swift            `GrocyAPI` protocol + `GrocyApi` URLSession implementation, entity enums
    GrocyViewModel.swift      Central @Observable state & actions (injected via environment)
    SwiftDataSync.swift       `SwiftDataSynchronizer`: diff/upsert API results into SwiftData
    APIError.swift            Unified error enum
    MasterData/ Stock/ ShoppingList/ Recipes/ MealPlan/ Chores/ Tasks/ Batteries/ Equipment/ User/ System/
    Calendar/ Due/ Reminders/ Print/ Pictures/ WebTables/ AppIntents/ Watch/ HomeAssistant/
    Preview/                  PreviewContainer + TestData/*.json (fixtures named after API endpoints)
  Views/                      Grouped by feature
    Navigation/               ContentView, PhoneTabNavigation, PhoneNavigationStyle (PhonePlace), AppTabNavigation, AppSidebarNavigation,
                              Navigation (NavigationItem router), GlobalSearchView, AccountView
    Calendar/                 The calendar (CalendarView): next up (the due agenda, DueItemRowView), month, week and day
    Stock/ ShoppingList/ Recipes/ MealPlan/ Chores/ Tasks/ Batteries/ Equipment/ MasterData/MD*/ Settings/ Onboarding/ Admin/ Scanner/
    Components/               Reusable form controls (MyTextField, MyToggle, MyDoubleStepper, ProductField, ...) and FilterCapsuleBar
    Additional/               ServerProblemView, FlowLayout, ...
  Helper/                     Logger, symbols, formatters, decoding helpers, deep links, AI matcher, reminders
Grocy Widget/                 WidgetKit extension: stock, shopping list, chores and tasks widgets
Grocy Watch Watch App/        watchOS companion app: shopping list, tasks and chores, data from the iPhone
Grocy MobileTests/            Unit tests (Swift Testing) in Model/, integration tests against a Grocy server in Integration/
Grocy MobileUITests/          UI tests (XCUIAutomation)
Grocy Watch Watch AppTests/   Unit tests of the Watch app (Swift Testing): WatchStore's pending check-offs, files and counts
Grocy Watch Watch AppUITests/ UI tests of the Watch app (XCUIAutomation), started from a fixed snapshot
TestServer/                   Docker Grocy server and scripts for the integration and UI tests
Changelogs/                   Release notes per version (Changelog_<version>.md, English + German)
Guides/<Topic>/               Feature and contributor guides (Home Assistant Ingress, Recipe Import, Translation)
Screenshots/ PrivacyPolicy/ Assets/   Non-code assets (Screenshots/README/ holds the README's screenshots)
```

The widget target compiles a few files from the app folder through membership exceptions: `Constants.swift`, `CookingActivityAttributes.swift`, `CookingTimerMetadata.swift`, `DateFormatter.swift`, `Decoder.swift`, `MySymbols.swift`, `APIError.swift`, `SharedModel.swift`, `ProductStatus.swift`, `VolatileStockModel.swift`, `Assets.xcassets`, and `Localizable.xcstrings`. Keep these files free of app-only dependencies such as `GrocyViewModel` or SwiftUI views from the app target. Don't break them, or the widget stops building.

The Watch app target compiles `SharedModel.swift`, `Model/Watch/WatchSyncModel.swift` and `Localizable.xcstrings` from the app folder the same way. The same rules apply.

## Architecture

### Data flow

```
Grocy REST API ──► GrocyApi (URLSession, async/await)
                     │  decoded Codable @Model objects
                     ▼
               GrocyViewModel (@MainActor @Observable)
                     │  SwiftDataSynchronizer.sync*()
                     ▼
               SwiftData store (App Group container)
                     │
                     ▼
               Views read via @Query / modelContext.fetch(FetchDescriptor)
               Views mutate via grocyVM.post/put/delete… then requestData()
```

1. **SwiftData is the offline cache and the views' source of truth.** Views read through `@Query` and filter in a computed property when the filter depends on `@State`, such as a search string. For types with many objects (the journals, a product's barcodes), `QueryResults` (`Views/Components/`) queries a `FetchDescriptor` made from the state. Never show the result of `modelContext.fetch` in a view without also querying the type: a fetch isn't observed, so the list stays empty or outdated after a sync. Fetching is fine in actions, and for what is computed again when a type changes: views that compute from thousands of objects (`StockView`, the calendar's badge) fetch in `.onStoreChange(of:perform:)`, which also runs when the view appears (`Views/Additional/StoreChanges.swift`) and keep the result in a **class** in `@State`. `@Query` would run their body after every save, and SwiftUI compares a struct in `@State` field by field, which reads every object in it.
2. **`GrocyViewModel` is the single façade for server interaction.** It's created in `Grocy_MobileApp.init` and injected with `.environment(grocyVM)`. Views access it with `@Environment(GrocyViewModel.self) private var grocyVM`. It also holds the few things that are needed without a view (users, user settings, system config, volatile stock, userfields, prices), loading and failure sets, and picture caches. Don't add in-memory mirrors of stored types: read them from SwiftData.
3. **Refreshes are driven by timestamps.** `requestData(objects:additionalObjects:)` fetches `system/db-changed-time` first and only reloads entities whose stored timestamp differs. Because that timestamp has one-second resolution, a write in the same second as a sync could be missed. So for a new timestamp the app also asks for `system/time`, and an entity loaded while that second isn't over yet is loaded once more at the next request (`UnsettledDBChangedTimes` in `SystemDBChangedTimeModel.swift`). Each view declares the entities it needs:
   ```swift
   private let dataToUpdate: [ObjectEntities] = [.locations]
   private func updateData() async { await grocyVM.requestData(objects: dataToUpdate) }
   ```
   and calls it from `.task {}` and `.refreshable {}`, and on the Mac, in the table layout, from `MacReloadToolbarItems` (Mac tables can't be pulled).
   - **Between launches:** `RememberedLoads` (`Model/System/`, a small file next to the store) keeps the timestamp of each entity whose data was saved, so a launch only loads what changed. It's only valid for the same server, API key, store and app build, and is cleared with the cached data. `LoadedEntity.canBeRemembered` excludes what is only kept in memory and `system/config`, which isn't in Grocy's database. `LoadedEntity.dependsOnDate` lists the answers that change with the date; they load again on the server's next day (`ServerClock`). **When you add an entity, check both**, and restore an in-memory mirror that something reads in `restoreFromStore`.
   - **Several at once:** `requestData` runs up to four loads at a time (`LoadLimiter`), ordered by `LoadedEntity.loadRank`: what the lists show first, what only adds details to them (stock entries, prices, …) last. They can finish in any order. An entity that needs another one first has to wait for it (the volatile stock waits for the user settings). Overlapping `requestData` calls share the load of an entity.
   - **Pull to refresh and the Reload button** go through `grocyVM.refresh { await updateData() }`, which also loads what this launch only took over from an earlier one.
   - **Off the main actor:** `BackgroundSynchronizer` (an actor with a `ModelContext` of its own per call) decodes each answer and compares it with the store. It only writes to **empty** tables (a first launch). An unchanged answer never reaches the main actor; otherwise only the objects that differ do, and `SwiftDataSynchronizer` applies them to the main context, so objects held by open views and forms stay valid. A type with unsaved changes in the main context (an open form) is compared there instead. `StoreGate` stops a background save that a logout, a cache reset or another server has overtaken: call `startNewGeneration()` before deleting data.
   - **Progress:** `LoadProgress` counts the entities being loaded, and `ServerStatusView` shows it in the place of the server status when loading takes longer than half a second (a connection problem comes first). Only that view and its modifiers read it, so nothing else is redrawn while it counts.
   - **Reset cache** goes through `grocyVM.resetCache()`, which loads everything again. `deleteAllCachedData()` alone leaves the lists that are open empty, for example behind the Mac's settings window.
   - `ObjectEntities` are the generic `/objects/{entity}` endpoints.
   - `AdditionalEntities` are the special endpoints: stock, volatile stock, system info and config, users, user settings, recipe fulfillments, chores.
4. **Writes go through the view model.** Use `postMDObject`, `putMDObjectWithID`, `deleteMDObject`, `postStockObject`, `shoppingListAction`, `executeChore`, and similar methods, then call `requestData` to resync. The server picks a new object's ID: `postMDObject` leaves out the `id` and returns it as `createdObjectID`, which the form sets on its object when it needs it afterwards (userfields, barcodes, pictures).
5. **Errors:** failed loads are tracked in `grocyVM.failedToLoadObjects` and `failedToLoadAdditionalObjects`. Views show `ServerProblemView()` when one of their `dataToUpdate` entities failed.
6. **Server reachability:** `grocyVM.connectionProblem` (`ConnectionProblem`, `Model/System/`) says why the server can't be used: offline, not reachable (also a proxy's 502–504) or an error answer. `requestData` reports each `db-changed-time` result (no checks in advance), and an `NWPathMonitor` reports the device's network. While there's a problem, `checkServerConnection()` runs every 30 seconds, when the network comes back and when the app becomes active, and then reloads what failed and what the views asked for meanwhile. `ServerStatusView` shows it (and the loading progress) unobtrusively, never as an alert: in the tab view's bottom accessory (`serverStatusAccessory`) or at the bottom of the sidebar (`serverStatusBar`, on iPhone with the sidebar navigation also on the pushed screens). Tapping it tries again.

### Persistence

- There are two `ModelContainer`s.
  - **Main store:** all Grocy data, stored at `sharedModelContainerURL()` in the App Group. Not synced to iCloud. The widgets don't open it (see Widgets below).
  - **Profile store:** `ServerProfile` and `LoginCustomHeader`, stored at `profiles.store` and synced with CloudKit (except on the simulator). It's exposed through custom environment keys `\.profileModelContext` and `\.profileModelContainer` (see `Helper/EnvironmentKeys.swift`).
- If the main store fails to migrate, it's deleted and rebuilt, because it's only a cache. Adding a new `@Model` type means registering it in the **main schema** in `Grocy_MobileApp.init`. If previews or tests need it, also add it to `PreviewContainer.modelTypes`.
- `GrocyViewModel` sets `modelContext.autosaveEnabled = false`. `SwiftDataSynchronizer` saves explicitly and rolls back on error.

### Navigation

- `NavigationItem` (in `Views/Navigation/Navigation.swift`) lists every top-level destination, and `Navigation` switches over it.
- `ContentView` chooses the navigation from the size class, the `phoneNavigationStyle` setting (`PhoneNavigationStyle`: `smart`, `tabs`, `sidebar`; iPhone) and `iPadTabNavigation` (iPad). macOS always uses the sidebar.
  - **iPhone (every width) and iPad in compact width:** the user picks the style in the app settings. `PhoneNavigationStyle.applies(in:)` decides where it applies; `ContentView` and the settings use it. On iPhone it applies in regular width too (the inner display of iPhone Duo), so opening or closing the device keeps the same navigation, its selected place and its pushed screens. `ContentView` keeps one `if` branch per navigation for the same reason. `PhoneTabNavigation` uses `.sidebarAdaptable`, so in regular width the tab bar can become a sidebar with the same places.
    - `smart` (default): `PhoneTabNavigation` with Stock, Shopping list, Recipes, Calendar and a search tab (`Tab(role: .search)`). `CalendarView` (see Calendar below) opens on "Next up", one agenda (`DueItem`) with swipe actions: products that are expired, overdue, due today or due soon (from the volatile stock, like the stock overview's filters), tasks, chores and batteries that are overdue, due today or due soon, and the meal plan entries of today and the coming week (`DueItem.mealPlanDays`) that aren't done. The kinds are in the order of the calendar colors and use them. Each kind can be hidden (`DueKindToggles`, stored in `dueHiddenKinds`; all shown by default), in the calendar's menu and the app settings. Each section can be collapsed (`dueCollapsedSections`). Its badge counts expired, overdue and due today. The complete lists (chores, tasks, batteries, equipment) open from the settings button. Product rows are keyed by the stock element's ID, which changes with every stock sync; keying them by product makes SwiftUI compare a deleted element and crash.
    - `tabs`: `PhoneTabNavigation` with up to four places the user chooses in `PhoneTabsSettingsView` (stored in `phoneTabs`), plus search.
    - `sidebar`: `AppSidebarNavigation`, which collapses to the sidebar list.
    - At most five tabs, so the system "More" list is never needed. `PhonePlace` lists every place that can be a tab; places that aren't tabs are pushed (`phonePlaceDestinations()`) and listed on `AccountView`. Server feature flags hide places.
    - `GlobalSearchView` searches stock, products, recipes and master data by name or exact barcode. Quick Scan sits in the tab view's bottom accessory, only while the search tab is selected. The app never restores the search tab at launch, because selecting it activates the search field.
    - Settings and master data open from the settings button (its own toolbar group, `ToolbarSpacer`), through `AccountView`: Settings first (visible without scrolling), the places that aren't tabs, then the master data lists directly (`MasterDataLinks`, shared with `MasterDataView`; their destinations are registered at the tab's stack root by `accountNavigationDestinations()`, because registered on the pushed page they aren't found). Value-based routes; a sheet conflicts with the lists' pull-down search field.
    - Deep links select a tab, or push the place onto the calendar tab (chores, tasks) or the first tab when it isn't a tab.
  - **iPad in regular width:** `AppTabNavigation` or `AppSidebarNavigation`.
- List → detail navigation uses `NavigationLink(value:)` plus `.navigationDestination(for:)`.
- Creating an item is a self-contained task, so it uses a `.sheet` on every platform, with a `NavigationStack` inside and a Cancel button in the form. On iOS the sheet zooms from the create button (`navigationTransition(.zoom…)`); on macOS it has `.presentationSizing(.form)`. Editing an existing item is pushed (`NavigationLink(value:)`).
- Deep links (opened by the widgets) are `grocy://stock/filter/<ProductStatus>`, `grocy://shoppinglist[/list/<id>]`, `grocy://chores/filter/<ChoreStatus>` and `grocy://tasks/filter/<TaskStatus>`. Widgets build them with `WidgetDeepLink` (`SharedModel.swift`); the app parses them with `GrocyDeepLink` (`Helper/DeepLinkHandler.swift`) and hands them over through the `DeepLinkManager` environment object.

### Other subsystems

- **Home Assistant Ingress:** `Model/HomeAssistant/`. A WebSocket-based authenticator obtains the ingress session. See `Guides/Home Assistant Ingress/`.
- **Apple Intelligence:** `Helper/AICategoryMatcher.swift` is an `actor` built on `FoundationModels`. It matches free text such as product names to categories conforming to `Categorizable`. Its answers are guided: the model can only choose one of the given names (or decline with an extra option). `Model/MasterData/ProductPropertySuggester.swift` uses it to suggest a new product's location, product group and quantity unit, with the household's similar products as examples; `MDProductFormView` shows its progress with `AppleIntelligenceProgressRow`. Gate it with `AppleIntelligenceStatus.isAppleIntelligenceAvailable` and the `useAppleIntelligence` setting.
- **Scanning:** `Views/Scanner/` uses VisionKit (`CodeScannerView`, a `DataScannerViewController`) for barcode scanning; there is no other scanner. One-off scans (product field, barcodes, server QR codes) use `CodeScannerSheetView`. Quick Scan works only on iOS. Opened by a button (the iPhone search tab's bottom accessory), it's a sheet (`quickScanSheet(isPresented:)`); opened from a tab (iPad) or the sidebar (`NavigationItem.quickScan`), it's shown in place. Barcode lookups can use `externalBarcodeLookup`.
- **Calendar:** `Views/Calendar/` and `Model/Calendar/`, like the Grocy web calendar (the place was called "Due" before; `PhonePlace.calendar` and the iPad tab keep the stored raw value and customization ID `due`). The sidebar lists it in its own section after equipment, like the web app. `CalendarMode`: "Next up" (the due agenda, in place of the web calendar's list), month (`CalendarMonthView`: titles in wide windows, dots and the selected day's list on iPhone), week and day (`CalendarTimelineView`: all-day events above the hours; an event without an end takes an hour, like in the web app). Month, week and day need `FEATURE_FLAG_CALENDAR`. `CalendarEvent.events` builds the same events as Grocy's `CalendarService`: products in stock on their due date, open tasks, chores and batteries on their next estimated time, and the meal plan (at the section's time, if it has one). Colors are the user settings `calendar_color_…` (`CalendarColorsFormView`, shared with the web app). Weeks start on `CALENDAR_FIRST_DAY_OF_WEEK`. "Add to Calendar" subscribes to Grocy's iCal feed (`/calendar/ical/sharing-link`) in the system's Calendar app through a `webcal://` link (Apple has no API to add a subscribed calendar), or copies the events into a "Grocy" calendar on the device with EventKit (`DeviceCalendarStore`, updated by `CalendarView` whenever the events change while the app runs; each copied event's URL carries its `CalendarEvent` id); it can also copy or share the link. Next up rows and calendar events share one context menu (`menuEntries(for:)`) with the same actions as each kind's own list; meal plan entries reuse `MealPlanEntryActionsView`, and `CalendarItemActions` holds their confirmations, the entry form and task deletion.
- **Reminders sync:** `Model/Reminders/`. `ReminderSync` holds the two-way rules (no EventKit, so they're unit-tested); `ReminderStore` applies them with EventKit. A shopping list, the tasks and the chores (`ReminderSyncTarget`) each sync with their own list in Reminders. Each reminder links to its Grocy object through its URL. Grocy decides names, notes and due dates; checking off and adding in Reminders come back (checking off a chore tracks it). Automatic syncs run after a reload of the data, on Reminders changes, every few minutes in the foreground and as a background app refresh task on iOS; the settings are in each area's settings page (`ReminderSyncSection`).
- **Cooking timers:** the cooking mode finds times in a step's text (`CookingDurationParser`, German and English, unit-tested), marks them and offers timer buttons. `CookingTimerStore` (shared by every cooking window) runs the timers; `CookingTimersBar` floats them above the bottom of the cooking mode. On iOS each timer is an AlarmKit timer (alert also when locked or silent; `NSAlarmKitUsageDescription` and `NSSupportsLiveActivities` in `Grocy-Mobile-Info.plist`) with a Live Activity drawn by `CookingTimerLiveActivity` in the widget extension, which shares `CookingTimerMetadata.swift` and `Constants.swift`. On the Mac, or without the AlarmKit permission, a timer alerts with a local notification. Timers aren't saved.
- **Cooking mode Live Activity (iOS):** while a cooking mode is open, `CookingLiveActivityController` (`Model/Recipes/`) shows it on the Lock Screen, in the Dynamic Island and in the Apple Watch's Smart Stack: the recipe, the page (mise en place, "Step 2 of 5", finished), the step's title and shortened text, and the next running timer of the recipe. The cooking mode starts it on appear and ends it on disappear; in between, the controller follows the `CookingSession` and `CookingTimerStore` with `withObservationTracking`, so it also updates in the background. `CookingActivityAttributes.swift` (shared with the widget extension) holds the attributes and `TurnCookingPageIntent`, a `LiveActivityIntent` behind the Back and Next buttons: it always runs in the app, which connects it to `CookingSession.active` in `CookingLiveActivityController.setUp()` at launch (also ending activities left over from a previous run). `CookingModeLiveActivity` in the widget extension draws it. The timers keep their own AlarmKit Live Activities, which alert.
- **Cooking voice control:** the cooking mode can be used hands-free. `CookingSession` (`Model/Recipes/`) holds the cooking mode's page, steps and ingredients and answers every command as a `LocalizedStringResource`; the cooking mode in front is `CookingSession.active`. Siri acts on it through `Model/AppIntents/CookingIntents.swift` (next and previous step, read a step, an ingredient's amount via `CookingIngredientEntity`, start a timer), with phrases in `GrocyAppShortcuts` (at most ten shortcuts in all). `CookingVoiceControl` is the cooking mode's own voice control without "Hey Siri": turned on with the microphone button (remembered in `cookingVoiceControl`), it listens with the Speech framework (on device where the language supports it; `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` in `Grocy-Mobile-Info.plist`), understands short German and English commands with `CookingVoiceCommandParser` (unit-tested) and says the answer with `AVSpeechSynthesizer`. The cook can interrupt the reading: the microphone uses voice processing (echo cancellation, `setVoiceProcessingEnabled`) and the speech is rendered with `write(_:toBufferCallback:)` and played through the same `AVAudioEngine` (`SpeechPlayback`), so the app keeps listening while it speaks and a command stops the reading; commands are matched at the end of the transcript (`command(atEndOf:)`). Voice processing is used on iOS only (on the Mac it fails with many audio devices); without it, the voice control listens while it speaks too, but ignores a command whose words are all in what it's reading (or read in the last 1.5 s), its own echo. The engine starts off the main thread (`AudioGraph`, a detached task of default priority, because Core Audio waits for its own default-priority threads). The engine needs `inputNode` used before it starts, or it raises an exception. `CookingVoiceStatusView` shows what it heard above the timers.
- **Recipe import (work in progress):** `Views/Recipes/Import/` (UI and the JSON-LD `RecipeParser`) and `Model/Recipes/Import/` (ingredient line parser, product/unit mapping, preparation HTML format) import schema.org/Recipe JSON-LD from websites as Grocy recipes. See `Guides/Recipe Import/RecipeImportGuide.md`, and update it when the import changes.
- **Printing:** the shopping list and recipes print like Grocy's print views. `Model/Print/` builds the documents as HTML (`ShoppingListPrintDocument`, `RecipePrintDocument`, shared style sheet in `PrintHTML`; unit-tested), and `HTMLPrinter` (`Helper/`) lays them out in an off-screen `WKWebView` (JavaScript off) and shows the system print panel: `UIPrintInteractionController` with the web view's print formatter on iOS, the web view's `printOperation` run as a sheet on the Mac. The shopping list's options (`ShoppingListPrintView`) are Grocy's user settings `shopping_list_print_*`, shared with the web app; with `FEATURE_FLAG_THERMAL_PRINTER` it can also print on the server's thermal printer. File > Print (⌘P, `PrintCommands`) uses the focused scene's `printAction`.
- **Batteries and equipment:** `Model/Batteries/` and `Model/Equipment/`, views in `Views/Batteries/` (overview with due filters, tracking, journal, battery details) and `Views/Equipment/` (list, details with the PDF manual via PDFKit, notes form). Battery due status is `BatteryStatus`. Non-picture files (PDF manuals) are fetched without `force_serve_as=picture`. Tracked times are sent as local `Y-m-d H:i:s`, the only format Grocy accepts.
- **User management:** `Views/Admin/` (list, form with picture and userfields, permission tree), reachable from the sidebar and on iPhone from the settings button; one's own profile is edited from the settings (`GrocyUserInfoView`). Grocy only lets admins read permissions, so `GrocyViewModel.checkCurrentUserIsAdmin()` reads the current user's own permissions to decide whether permission actions are shown; other permission checks are left to the server, whose error message the forms show. Per-user settings of other users and sessions aren't in Grocy's API.
- **App icons (iOS and iPadOS):** the primary icon is `AppIcon.icon`; the alternate icons (`AppIcon-Snowy`, `-Christmas`, `-Version3`, `-Classic`, `-Notepad`, all `.icon` files from Icon Composer) are listed in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. `AppIconChoice` (`Helper/`) lists them with their titles ("Modern" is the primary icon) and preview pictures in `AppIconPreviews.xcassets`; `AppIconPicker` (`Views/Settings/`, in General) sets one with `UIApplication.setAlternateIconName`. The Mac has no alternate icons. A new icon needs all three: the `.icon` file, the build setting entry and an `AppIconChoice` case with its preview. The Watch app has its own `AppIcon.icon`.
- **Widgets:** `Grocy Widget/` bundles the stock, shopping list, chores and tasks widgets (`AppIntentTimelineProvider`s, also on the Lock Screen). They never open SwiftData. After each sync, `GrocyViewModel` writes small `Codable` summaries (`WidgetStockSummary`, `WidgetShoppingListSummary`, `WidgetDueSummary`) to the App Group's `UserDefaults` via `WidgetSharedStore` (`Model/SharedModel.swift`) and reloads the matching timeline. `deleteAllCachedData` clears them. The app's language override is shared too, so widgets use the same language.
- **Watch app:** `Grocy Watch Watch App/` never talks to the Grocy server. On iOS, `WatchSync` (`Model/Watch/WatchSync.swift`) sends a `WatchSnapshot` with the widgets' shopping list, tasks and chores summaries as the WatchConnectivity application context after each widget update and on logout. The watch keeps the last snapshot in a file and sends check-offs as `WatchAction`s with `transferUserInfo`, so they wait until the iPhone is reachable, and also with `sendMessage` while it's reachable (immediate, and `transferUserInfo` doesn't deliver between simulators). The iPhone carries out each action once with the app's login and lists the handled action IDs in the next snapshot, which is when the watch stops showing them as pending.

## Coding Conventions

### Models (`Model/`)

- API entities are SwiftData models: `@Model class X: Codable, Equatable, Identifiable`, with `@Attribute(.unique) var id: Int`.
- Name master-data types `MD<Thing>` (`MDLocation`, `MDProduct`, …) and declare a plural typealias: `typealias MDLocations = [MDLocation]`.
- Write explicit `CodingKeys` that map snake_case API keys. A property that collides with Swift or `CustomStringConvertible` gets a prefix, for example `mdLocationDescription = "description"`.
- Write a custom `init(from:)` wrapped in `do { … } catch { throw APIError.decodingError(error: error) }`. Grocy returns numbers and bools inconsistently (`1`, `"1"`, `true`), so **always** use the flexible helpers in `Helper/Decoder.swift`: `decodeFlexibleInt`, `decodeFlexibleBool`, `decodeFlexibleDouble`, and their `IfPresent` variants. Dates are parsed with `getDateFromString`.
- Provide `encode(to:)` and a memberwise `init` with defaults. New objects use `id: Int = -1` until the server answers with their ID.
- Conform to `SyncedModel` in `Model/SyncedModel.swift`: `hasSameContent(as:)` compares all fields, so `SwiftDataSynchronizer` only writes what changed (every save makes all `@Query`s fetch again), and `syncKey` identifies the object on the server. Don't rely on the default `==`: without its own `==`, a `@Model` compares by identity, so a decoded object never equals the stored one. Add the model's fixture to `unchangedDataIsNotWritten` in `SwiftDataSyncTests`.
- Request bodies that differ from the entity get their own small `Codable` structs, for example `ProductBuy`, `ChoreExecuteModel`, and `GrocyUserPOST`.

### API layer

- Add new endpoints to the `GrocyAPI` protocol and implement them in `GrocyApi`, using the private `call` / `callAPI` / `callEmptyResponse` helpers. Then expose a thin wrapper on `GrocyViewModel`. Views never call `grocyApi` directly.
- Throw `APIError` cases. Show `apiError.displayMessage` to the user.
- Use `async`/`await` only. Don't add new Combine code. The leftover `internal import Combine` in `RecipePreparationEditorView` is legacy.

### Views

- One view per file, named `<Feature><Role>View`: `…sView` (list), `…RowView`, `…FormView`, `…FilterView`, `…FilterCapsuleView`, `…FilterActionsView`. Master-data views live in `Views/MasterData/MD<Thing>/`.
- A standard list screen (see `MDLocationsView`) has:
  - `@Environment(GrocyViewModel.self)`
  - a `@Query` of all objects, a computed property that filters them by `searchString`, and `isEmpty` of the query for the empty state
  - `ContentUnavailableView` for "nothing defined", wrapped in `EmptyDataView(objects:additionalObjects:)` with the entities that decide whether the list is empty, so it says "Loading…" until their first load is done; and `ContentUnavailableView.search` for "no results"
  - swipe-to-delete with a confirmation `.alert`
  - `.task` + `.refreshable` calling `updateData()`, and on the Mac, while the table layout is selected (`isShown: layout == .table`), a Reload button with ⌘R whose arrows turn while it reloads: `MacReloadToolbarItems` (`Views/Additional/MacReload.swift`) in the view's own toolbar, declared right before the primary actions, so it's the first trailing item with a spacer after it (`separated: false` when no actions follow)
  - `.searchable`, and a `ToolbarItemGroup(placement: .primaryAction)` "Create" button
- **Toolbar layout** (every overview and journal, `Helper/ToolbarPlacements.swift`): what changes which items a list shows (filter first, then sort, show done, the Mac's layout or period picker) goes in `.navigation`, at the leading edge; what does something (create, stock actions, share, …) in `.primaryAction`, at the trailing edge. A journal button goes in `.journal`: the center of a Mac window (the HIG's place for "common, useful controls"), the first trailing item, in a group of its own, on iPhone and iPad, whose bar has the title in the center. In a sheet, a `ToolbarSpacer` keeps Close apart from the filter and sort buttons. Forms keep `.cancellationAction` / `.confirmationAction`.
- A standard form screen (see `MDLocationFormView`) has:
  - `init(existing…: X? = nil)` that seeds `@State var item = existing ?? X()`
  - live validation state (`isNameCorrect`) updated in `.onChange`
  - `isProcessing`, `isSuccessful: Bool?`, and `errorMessage` state, with `ErrorMessageView` at the top of the `Form`
  - `.formStyle(.grouped)`
  - toolbar items with `.cancellationAction` / `.confirmationAction`, `Button(role: .cancel/.confirm)`, and `.keyboardShortcut`
  - dismissal on success, plus `.sensoryFeedback(.success/.error, …)`
- Build forms from the shared components in `Views/Components/` (`MyTextField`, `MyTextEditor`, `MyToggle`, `MyDoubleStepper`, `MyIntStepper`, `ProductField`, `AmountSelectionView`, …) rather than raw controls, so styling and validation stay consistent.
- **SF Symbols:** never hard-code symbol names in views. Use or add constants in `Helper/MySymbols.swift` (`MySymbols.delete`, `MySymbols.save`, …), named after their meaning rather than the symbol (e.g. `ownServer` vs. `homeAssistant`).
- **Colors:** use the asset catalog colors `Color(.GrocyColors.grocyRed)`, `grocyBlueBackground`, etc.
- **Spacing and sizes:** no ad-hoc numbers. Use the `Spacing` scale (`hairline` … `xLarge`) and the named `Sizes` (`minimumHitTarget` = 44 pt, …) in `Helper/Constants.swift`. Tap targets are at least 44 pt.
- **Platform differences:** use `#if os(iOS)` / `#if os(macOS)` inline. macOS-specific sizes live in `Helper/Constants.swift`.
- **Liquid Glass:** glass belongs to the navigation layer (toolbars, tab bar, bars floating above content), never to the content layer (list rows, cards). Use the system styles (`.buttonStyle(.glass)` / `.glassProminent`) instead of hand-made glass, and don't nest glass effects.
- **Settings:** structured like the system settings. On iOS, `SettingsView` is a list with the account on top (`SettingsAccountRow`, opening `SettingsAccountView` with the user, the server, reset cache and logout), then General (`SettingsAppView`), one page per area named like the area (Stock, Shopping list, …, hidden when the server turns the area off), then App log and About. On macOS, the `Settings` scene shows `MacSettingsView`: the same pages as panes of a `TabView` (one `Tab` with a `Label` per page, each in its own `NavigationStack` with `settingsDestinations()` and the fixed `Sizes.macOSSettingsWidth/Height`). The app log, About, a recipe's cooking mode (`AppWindow.cooking`, one window per recipe ID, `RecipeCookingWindow`) and the stock, chores and batteries journals (`AppWindow.journal`, `JournalWindow`: the interaction routers open them through `journalWindows(for:)` instead of their sheet) and a product's overview and stock entries (`AppWindow.product`, `ProductWindow`, opened through `productWindows(for:)`) are windows of their own on macOS (`Window` scenes `AppWindow.appLog` in the Window menu, `AppWindow.about` from the app menu's "About Grocy Mobile", `AboutCommands`). A new settings page goes into both.
- **Quick filter capsules:** each overview's `…FilterActionsView` puts its `…FilterCapsuleView`s in a `FilterCapsuleBar` (horizontal scroll view with a `GlassEffectContainer`). Style capsules with `filterCapsuleStyle(tint:)`. Show the bar with `.floatingTopBar { … .padding(.vertical, Spacing.small) }` on the list or scroll view, on all platforms (also for other bars above an overview with a large title, like the meal plan's period switcher). On iOS it's an overlay plus a constant top `contentMargins` of the bar's height, not a `safeAreaBar` or `safeAreaInset`: a bar in the safe area below a large title feeds back into the title's collapse, so scrolling back to the top can leave the title stuck half collapsed and flickering, with the search field hidden. (On macOS it stays a `safeAreaBar`.) Don't put it in a `List` section: the row background draws a white box around the glass. Apply `.refreshable` **before** `.floatingTopBar`: the refresh action is an environment value, so applied after it, it reaches the bar's horizontal scroll view too, and the capsules get pull-to-refresh.
- **Previews:** every view gets a `#Preview(traits: .previewData)`, usually wrapped in a `NavigationStack`. The `.previewData` trait injects an in-memory `PreviewContainer` (seeded from `Model/Preview/TestData/*.json`) and a `GrocyViewModel`. Forms provide separate "Create" and "Edit" previews.

### State & settings

- Use `@State private var` for view state and `@Observable` (not `ObservableObject`) for shared state.
- Settings go in `@AppStorage("key")`. In `@Observable` classes, mark `@AppStorage` properties `@ObservationIgnored`. Some keys are read in several places (`isLoggedIn`, `isDemoModus`, `localizationKey`, `selectedServerProfileID`, …), so reuse the exact key strings.
- The app overrides the locale with `.environment(\.locale, Locale(identifier: localizationKey))`. It doesn't depend only on the system language.
- Where `localizationKey` comes from is `AppLanguage.Mode` (stored under `AppLanguage.modeStorageKey`): `system` (default) uses the first of the system's preferred languages that the app has, set when the app becomes active; `server` follows the Grocy server's language (`LOCALE` of `system/config`, the user's language in Grocy), set by `GrocyViewModel` whenever the config is loaded, also right after the login, and the system's language without a server (after the logout); `chosen` keeps a language picked in the settings. The settings' picker offers "System language" and "Server language" next to the languages. `AppLanguage` (`Helper/`) lists the languages and maps Grocy's locale names (`zh_CN`, `pt_BR`, …) to the app's tags.

### Concurrency

- Code is `@MainActor` by default. Mark pure helpers `nonisolated` when they're used from non-main contexts, as in `MySymbols` and the decoder extensions. Long-running independent services such as `AICategoryMatcher` are `actor`s.
- Start async work from views with `.task {}` or `Task { await … }` inside button actions.

### Logging

- Use `GrocyLogger.info/debug/warning/error(...)` (an OSLog wrapper with subsystem `georgappdev.Grocy`), not `print`. Logs appear in the in-app `LogView`. Successful and failed server actions are logged in the style `"Deleting location was successful."` / `"… failed. \(error)"`.

### Localization

- UI strings are English `LocalizedStringKey` literals, extracted automatically into `Grocy Mobile/Localizable.xcstrings`. Reusable components take `LocalizedStringKey` parameters.
- Permission prompts live in `InfoPlist.xcstrings` (the English text is also the `INFOPLIST_KEY_…` build setting, keep both equal), and Siri phrases in `AppShortcuts.xcstrings`. Translate new entries there, at least into German.
- Prefer reusing existing keys ("Save", "Delete", "Cancel", "Name", "Required", …) over near-duplicates. German is the most complete translation. Contributors translate with the workflow in `Guides/Translation/TRANSLATION.md`.

#### Adding strings to a String Catalog

Xcode keeps the keys of an `.xcstrings` file in an order of its own. If a key is in the wrong place, or the file is written in another format, Xcode rewrites the whole file at the next build, a diff of tens of thousands of lines.

- **With Xcode:** build, so that Xcode adds the strings used in code itself. Then translate them in the String Catalog editor or with Xcode's MCP tools (`StringCatalogWriteTranslation`; `StringCatalogWriteStrings` is only for strings that aren't in code). Don't edit the JSON as well. Don't run `xcstringstool sync` without `--skip-marking-strings-stale`: it deletes untranslated entries it doesn't find in its input, and versions before Xcode 27.3 sort the file by code point.
- **Without Xcode (for example on Linux):** insert the new entries as text, and leave every other line alone. Never load the file and write it back with `json.dump` or `JSON.stringify`, and never sort it with `sort_keys` or `sorted()`.
  - **Place:** the order is Foundation's `localizedStandardCompare` (case-insensitive, numbers by value, punctuation counts). It's neither code point order nor lowercase order. `Intl.Collator` in Node gives the same order. This prints the key whose entry the new one goes directly after:
    ```bash
    node -e '
    const [file, key] = process.argv.slice(1);
    const { strings } = JSON.parse(require("fs").readFileSync(file, "utf8"));
    const order = new Intl.Collator("en", { numeric: true }).compare;
    const before = Object.keys(strings).filter((k) => order(k, key) < 0).sort(order).pop();
    console.log(key in strings ? "The key already exists" : JSON.stringify(before ?? "(first entry)"));
    ' "Grocy Mobile/Localizable.xcstrings" 'New key'
    ```
  - **Format:** two spaces per level, a space before and after the colon (`"key" : {`), and UTF-8 characters as they are, not as `\u` escapes. Inside an entry, all keys are in code point order, also the languages (`de` before `en`, `pt-BR` before `pt-PT`). An empty entry is `{`, an empty line and `}`. Xcode writes no newline at the end of the file; keep the end of the file as it is.
  - **Key:** exactly what Xcode extracts from the code, with the format specifiers of the interpolated types (`%@` for a `String`, `%lld` for an `Int`). Otherwise Xcode adds a second entry and marks yours as stale. Don't set `extractionState` for a string used in code.
  - **Translations:** `"state" : "translated"`, at least for German.
- **Check before committing:** `git diff --stat` may only show the lines of your own entries. If it shows thousands of lines, undo the change to the file and insert the entries as described above.
- **Until the file is sorted again:** since December 2026, `Localizable.xcstrings` has entries in the wrong place, so building in Xcode sorts the whole file. Don't commit that together with other work, and don't sort the file along the way: it gets a commit of its own. Until then, insert new entries as text, on the Mac too, after the key the command above prints. Remove this point once the file is sorted.

### File headers & style

- Keep the standard Xcode file header (`//  File.swift`, `//  Grocy Mobile`, `//  Created by … on dd.MM.yy.`).
- Use 4-space indentation, `// MARK: -` sections in larger files, PascalCase types, and camelCase members. Avoid force-unwraps in new code.

### Formatting (swift-format)

The whole codebase is formatted with Apple's `swift-format` (ships with Xcode, `xcrun swift-format`). The configuration is `.swift-format` in the repository root (4 spaces, 160 columns, one argument per line once a call wraps). Don't change it without being asked.

**After every change, format the Swift files you touched, then lint them:**

```bash
xcrun swift-format format -i -p <changed .swift files>
xcrun swift-format lint -p <changed .swift files>
```

To format all changed files at once: `git diff --name-only --diff-filter=d HEAD -- '*.swift' | tr '\n' '\0' | xargs -0 xcrun swift-format format -i -p`. For the whole codebase: `xcrun swift-format format -i -r -p "Grocy Mobile" "Grocy Widget" "Grocy Watch Watch App" "Grocy MobileTests" "Grocy MobileUITests"`.

- Format before building, and build afterwards: some rules rewrite code (`FileScopedDeclarationPrivacy`, `NoAccessLevelOnExtensionDeclaration`, `OrderedImports`, `UseShorthandTypeNames`, …).
- Fix new lint warnings in code you wrote. The remaining warnings in existing code (`AlwaysUseLowerCamelCase` on names like `chinese_simplified` or snake_case API types, a few `ReplaceForEachWithForLoop`) can't be fixed automatically and are left alone; don't rename them as a side effect.
- Don't hand-format against the tool or add `// swift-format-ignore` without a reason in the comment.

## Building & Testing

- **CI:** `.github/workflows/ci.yml` runs on every pull request and push to main on GitHub's `xcode-27` runner image (the project needs Xcode 27): the `Grocy MobileTests` unit tests on an iPhone simulator (`.github/scripts/pick-simulator.py` picks one; integration suites skip themselves), the Watch app's unit and UI tests on an Apple Watch simulator (`pick-simulator.py watchOS`), and a swift-format check, which fails if `swift-format format` would change a file, followed by a non-strict lint. Keep it green.
- **Watch tests:** the `Grocy Watch Watch App` scheme's Test action runs `Grocy Watch Watch AppTests` and `…UITests`. The shared types (`WatchSnapshot`, `WatchAction`, `WatchActionLog`) are tested in the iOS tests (`WatchSyncModelTests`); the watch tests cover `WatchStore` and the screens. Tests create their store with `WatchStore(directory:usesSession: false)`: its own folder, and WatchConnectivity is never activated. The UI tests pass a `WatchSnapshot` as JSON in the launch environment (`GROCY_WATCH_UITEST_SNAPSHOT`, read by `WatchUITestConfiguration`, DEBUG only; an empty value starts without data), so they need neither an iPhone nor a server. List footers only exist once they're scrolled on screen.

- Build and run through Xcode, using the `BuildProject` / `RunProject` tools when available. The scheme is `Grocy Mobile`. For local testing without your own server, use **Demo mode**, which connects to `https://demo.grocy.info`.
- Use `XcodeRefreshCodeIssuesInFile` for quick type-checking after edits, and `RenderPreview` to check views against the preview data.
- Unit tests in `Grocy MobileTests/Model/` use Swift Testing (`import Testing`, `@Test`, `#expect`); write new tests that way. Only the fixture decoding tests (`Test_Models.swift`) are still XCTest. UI tests use XCUIAutomation.
- When adding a new entity, add a JSON fixture to `Model/Preview/TestData/`, named after the API path with `/` replaced by `__` (for example `objects__locations.json`), and load it in `PreviewContainer`.
- The test target is hosted by the app (`TEST_HOST`) and builds in Swift 5 mode **without** default MainActor isolation, so mark suites that touch `GrocyViewModel` or SwiftData `@MainActor`. Keep its deployment targets equal to the app's, or `@testable import Grocy_Mobile` fails to compile.

### Integration tests against a real Grocy server

Integration tests live in `Grocy MobileTests/Integration/` and run against a throwaway Grocy server, built in Docker from a local clone of [grocy/grocy](https://github.com/grocy/grocy) (default `TestServer/grocy-<version>`, one gitignored clone per version; override with `GROCY_SOURCE_DIR`), pinned to Grocy 4.8.0, the newest supported version (`GROCY_VERSION`; a missing clone is cloned at that tag; set `GROCY_VERSION=4.7.1` to test the older one). Details are in `TestServer/README.md`.

- **Run:** `TestServer/run-integration-tests.sh [destination]` starts the server, runs the `Grocy MobileTests` target with the server configured, and stops the server again (`KEEP_SERVER=1` keeps it running). Docker Desktop must be running.
- **Server control:** `TestServer/grocy-test-server.sh start|stop|restart|status|logs`. It listens on `http://localhost:9290` with API key `grocy-mobile-integration-tests`. Every start creates an **empty database** (production mode, auth on); the only seeded data is what Grocy's migrations create (e.g. the location "Fridge").
- **Configuration:** tests read `GROCY_TEST_SERVER_URL` / `GROCY_TEST_API_KEY` from the environment. With `xcodebuild`, pass them as `TEST_RUNNER_GROCY_TEST_SERVER_URL=…`; in Xcode, add them to the scheme's test environment. Without the URL, integration suites are **skipped**, so the normal test run stays offline.
- **Shared helpers:** `GrocyTestServer.swift` provides the `.integration` tag, the `isConfigured` / `notConfiguredComment` gate, and `makeLoggedInViewModel()`, which creates a `GrocyViewModel` on empty in-memory stores (CloudKit disabled) and logs in via `checkServer`. Keep the returned `ModelContainer`s alive in the suite.

Adding a suite for another entity (use `MDLocationIntegrationTests.swift` as the template):

1. Create `Grocy MobileTests/Integration/<Thing>IntegrationTests.swift`, a `@MainActor struct` with
   `@Suite("…", .tags(.integration), .serialized, .enabled(if: GrocyTestServer.isConfigured, GrocyTestServer.notConfiguredComment))`
   and an `init() async throws` that calls `GrocyTestServer.makeLoggedInViewModel()`.
2. Test the way the views do it: write through `grocyVM` (`postMDObject` and its `createdObjectID`, `putMDObjectWithID`, `deleteMDObject`, …), resync with `requestData(objects:)`, then assert on the server (`grocyVM.grocyApi.getObject…`) **and** on SwiftData (`container.mainContext.fetch`).
3. Resync after a write with a plain `requestData`, as the views do (see `syncLocations()`). Grocy's `db-changed-time` has one-second resolution, but the app handles writes in the same second as the last sync (`UnsettledDBChangedTimes`, tested by `writeInSameSecondAsLastSyncIsPickedUp`), so there's no need to clear cached timestamps.
4. Make tests independent of each other and of the server's contents: use unique names (`UUID`), create your own fixtures, and delete them with the `withCleanup` pattern (it also runs when a test fails). Create the entities a test depends on (e.g. a location and quantity unit before a product) inside that test.
5. Check the server's supported version still matches `GrocyAPP.supportedVersions` when updating the Grocy clone.

UI tests against the same server live in `Grocy MobileUITests/` (XCTest + XCUIAutomation; see `TestServer/README.md`). Subclass `GrocyUITestCase`, which provides the server gate, `createObject` fixtures (deleted after each test), `launchApp()`, `openMasterData(_:in:)`, platform-aware element helpers and `attachScreenshot`. Examples: `MDLocationUITests.swift` (one screen in depth), `MDMasterDataUITests.swift` (the same check across all master data types), `PhoneNavigationUITests.swift` (every place in the three iPhone navigation styles; `launchApp(phoneNavigationStyle:phoneTabs:)` pins the style). On iPhone, master data is reached through the settings button, not a tab.

- The test passes `GROCY_UITEST_SERVER_URL` / `GROCY_UITEST_API_KEY` in the app's launch environment. That turns on `UITestConfiguration` (DEBUG only): in-memory stores and a direct login, so the installed app's data, login and iCloud profiles are never touched. Launch arguments like `-isLoggedIn YES -onboardingNeeded NO -localizationKey en` go to UserDefaults' argument domain and aren't persisted.
- Run them on macOS **and** an iOS simulator. On macOS, use `click()` instead of `tap()` (taps don't trigger navigation there), and read static text from `value` (iOS uses `label`).
- Attach screenshots (`XCTAttachment`, `.keepAlways`) of each screen, so the layout can be reviewed per platform from the result bundle (`xcrun xcresulttool export attachments`).

## Checklist: Adding a New Grocy Entity

1. Create the `@Model` in `Model/<Area>/`, following the model conventions above (flexible decoding, `CodingKeys`, `SyncedModel`, typealias).
2. Add a case to `ObjectEntities` (or `AdditionalEntities`) in `GrocyAPI.swift`.
3. Add a property to `GrocyViewModel` and a `case` in `fetchAndSyncObject` (or `fetchAndSyncAdditionalObject`) that calls `loadAndSync(...)`. Add it to `deleteAllCachedData` if applicable. Check `LoadedEntity.canBeRemembered`, `dependsOnDate` and `loadRank`, and give it a title in `ServerStatusView`.
4. Register the type in the main `Schema` in `Grocy_MobileApp.init` and in `PreviewContainer.modelTypes`, then add a fixture.
5. Add the views (`…sView`, `…RowView`, `…FormView`), a `NavigationItem` case if it's a top-level destination, and routes in `Navigation`, the sidebar, and the tab navigation.
6. Add symbols to `MySymbols`, and check that new strings appear in `Localizable.xcstrings`.

## Local Tooling: swift-format and Axiom

The maintainer develops locally with two tools, and agents working on this repository use them the same way:

- **swift-format** (see Formatting above): the code is formatted and linted with `xcrun swift-format` and the repository's `.swift-format`. Run `format -i` and then `lint` on every Swift file you changed before you commit or open a pull request, also when the change is small. CI fails the pull request otherwise. Without Xcode (for example on Linux), say in the pull request that the files weren't formatted locally, and check the CI result.
- **Axiom** (the Axiom skills for Claude Code, iOS and Apple-platform development): consult the matching Axiom skill **before** writing or reviewing Swift code, and let it shape the change, not only check it afterwards. Start with the router skill for the area: `axiom-swiftui` (views, navigation, layout, Liquid Glass), `axiom-concurrency` (actors, `@MainActor`, `Sendable`), `axiom-data` (SwiftData, CloudKit, Codable), `axiom-testing` (Swift Testing, XCUIAutomation), `axiom-build` (build failures, Xcode), `axiom-integration` (widgets, Live Activities, App Intents, Reminders, AlarmKit), `axiom-ai` (FoundationModels), `axiom-accessibility`, `axiom-performance` and `axiom-shipping` (App Store). A change that spans areas uses each of them. Axiom's facts about the newest OS and Xcode versions take precedence over memory. Where Axiom and this file disagree, this file wins for this project's conventions; point out the difference. Say in the pull request which Axiom skills were used. If the Axiom skills aren't available in your environment, say so instead of claiming to have followed them.
- Docs-only changes (Markdown, images) need neither, but changes to the conventions in this file should still be checked against the matching Axiom skill.

## Agent Ground Rules

- Keep changes scoped to the request. Don't reformat unrelated code or edit the `.xcuserstate` / `project.xcproj` files unless that's needed.
- Look up new or unfamiliar Apple APIs (Liquid Glass, FoundationModels, iOS 27 SwiftUI changes) in the documentation instead of guessing.
- Check both platforms: code that compiles on iOS can fail on macOS (and the reverse) because of `UIKit`/`AppKit` APIs and `#if os(...)` branches.
