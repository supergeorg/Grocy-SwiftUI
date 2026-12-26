//
//  GrocyModel.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 13.11.20.
//

import AppIntents
import Foundation
import Network
import OSLog
import SwiftData
import SwiftUI
import WebKit
import WidgetKit

@MainActor
@Observable
class GrocyViewModel {
    var grocyApi: GrocyAPI

    let modelContext: ModelContext
    /// The containers of `modelContext` and `profileModelContext`. A context doesn't keep its container alive, so the view model
    /// does: a delayed task (the calendar widget's update) may still fetch after whoever made the container let it go,
    /// which traps in SwiftData (it crashed the test host when a test's in-memory container was released).
    @ObservationIgnored private let modelContainers: [ModelContainer]
    let profileModelContext: ModelContext?
    private let swiftDataSync: SwiftDataSynchronizer
    @ObservationIgnored private let backgroundSync: BackgroundSynchronizer
    @ObservationIgnored private let storeGate = StoreGate()

    var aiCategoryMatcher: AICategoryMatcher?

    /// Quick Scan's last choices (store, locations, due dates, prices). Kept until the app quits, and forgotten with the cached data,
    /// because the IDs belong to this server.
    let quickScanSession = QuickScanSession()

    @ObservationIgnored @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    /// The pending update of the calendar widget, which combines several syncs (`scheduleWidgetCalendarUpdate`).
    @ObservationIgnored private var widgetCalendarTask: Task<Void, Never>?
    /// What this launch last wrote to the shopping list widget.
    @ObservationIgnored private var widgetShoppingLists: [WidgetShoppingListSummary.List]?
    /// How far loading is, for the status view. An object of its own, so nothing else is redrawn while it counts.
    @ObservationIgnored let loadProgress = LoadProgress()
    @ObservationIgnored @AppStorage("isDemoModus") var isDemoModus: Bool = false
    @ObservationIgnored @AppStorage("demoServerURL") var demoServerURL: String = GrocyAPP.DemoServers.noLanguage.rawValue
    @ObservationIgnored @AppStorage("localizationKey") var localizationKey: String = "en"
    @ObservationIgnored @AppStorage("timeoutInterval") var timeoutInterval: Double = 60.0
    @ObservationIgnored @AppStorage("autoReload") private var autoReload: Bool = false
    @ObservationIgnored @AppStorage("autoReloadInterval") private var autoReloadInterval: Int = 0
    @ObservationIgnored @AppStorage("selectedServerProfileID") private var selectedServerProfileID: UUID?
    @ObservationIgnored @AppStorage("useAppleIntelligence") var useAppleIntelligence: Bool = true

    @ObservationIgnored var refreshTimer: Timer?
    /// The automatic login started at launch. `requestData` waits for it, so the views' first `.task` doesn't run before the API is configured.
    @ObservationIgnored private var loginTask: Task<Void, Never>?

    var systemInfo: SystemInfo?
    var systemDBChangedTime: SystemDBChangedTime?
    var systemConfig: SystemConfig?
    var userSettings: GrocyUserSettings?

    /// Whether the server's Grocy version has a feature that only newer supported versions have (see `GrocyAPP.ServerFeature`).
    func serverSupports(_ feature: GrocyAPP.ServerFeature) -> Bool {
        GrocyAPP.version(systemInfo?.grocyVersion.version, supports: feature)
    }

    var users: GrocyUsers = []
    var currentUser: GrocyUser? = nil
    /// Whether the logged-in user has the ADMIN permission, `nil` until `checkCurrentUserIsAdmin()` knows.
    var isCurrentUserAdmin: Bool? = nil
    /// Each product's last purchase and average price, for the stock table (kept in memory only).
    var productsLastPurchased: ProductsLastPurchased = []
    var productsAveragePrice: ProductsAveragePrice = []
    var volatileStock: VolatileStock? = nil

    var mdUserFields: MDUserFields = []
    var mdUserEntities: MDUserEntities = []
    var mdUserObjects: MDUserObjects = []

    var stockProductDetails: [Int: StockProductDetails] = [:]
    var stockProductLocations: [Int: StockLocations] = [:]
    var stockProductEntries: [Int: StockEntries] = [:]
    var stockProductPriceHistories: [Int: ProductPriceHistories] = [:]
    var choreDetails: [Int: ChoreDetails] = [:]

    var lastStockActions: StockJournal = []

    var failedToLoadObjects = Set<ObjectEntities>()
    var failedToLoadAdditionalObjects = Set<AdditionalEntities>()
    var failedToLoadErrors: [Error] = []

    /// Set while the server can't be used, cleared by the next request it answers. Shown in a small status capsule.
    var connectionProblem: ConnectionProblem?
    /// When the server last answered, shown with a connection problem, so the person knows how old the data is.
    var lastServerContact: Date?
    @ObservationIgnored private let networkMonitor = NWPathMonitor()
    /// Whether the device has a network connection. It doesn't say whether the app may access the local network.
    var isDeviceOnline: Bool { networkMonitor.currentPath.status == .satisfied }
    /// Tries the server again regularly while it can't be used, so the problem goes away by itself.
    @ObservationIgnored private var connectionRetryTask: Task<Void, Never>?
    /// Set while a server check runs, so the button, the retries and the network monitor don't ask at the same time.
    @ObservationIgnored private var isCheckingServer = false
    /// What the views asked for while the server couldn't be used. Loaded as soon as it answers again.
    @ObservationIgnored private var pendingObjects = Set<ObjectEntities>()
    @ObservationIgnored private var pendingAdditionalObjects = Set<AdditionalEntities>()

    var timeStampsObjects: [ObjectEntities: SystemDBChangedTime] = [:]
    var timeStampsAdditionalObjects: [AdditionalEntities: SystemDBChangedTime] = [:]
    /// The entities whose data is there, loaded by this launch or taken over from an earlier one. It only changes when an
    /// entity's first load finishes, so the lists that read it aren't redrawn by every reload.
    private var loadedEntities = Set<LoadedEntity>()
    /// Entities loaded at a `db-changed-time` that may still hide a write in the same second (see `UnsettledDBChangedTimes`).
    @ObservationIgnored private var unsettledLoads = UnsettledDBChangedTimes<LoadedEntity>()
    /// When the last load of an entity asked the server.
    @ObservationIgnored private var loadStarts: [LoadedEntity: ContinuousClock.Instant] = [:]
    /// The server's date at the last load, because some answers depend on it (`LoadedEntity.dependsOnDate`).
    @ObservationIgnored private var loadDays: [LoadedEntity: String] = [:]
    /// What earlier launches loaded, so this one only loads what changed since.
    @ObservationIgnored private let rememberedLoads: RememberedLoads
    /// The entities whose stored data this launch took over without asking the server for it.
    @ObservationIgnored private var loadedByEarlierLaunch = Set<LoadedEntity>()
    @ObservationIgnored private var serverClock = ServerClock()
    @ObservationIgnored private var serverTimeRequest: (timeStamp: SystemDBChangedTime, task: Task<Void, Never>)?
    @ObservationIgnored private var runningLoads: [LoadedEntity: RunningLoad] = [:]
    /// Four at a time, so slow answers (volatile stock, recipe fulfillments) don't hold up the others, and a small server
    /// isn't flooded.
    @ObservationIgnored private let loadLimiter = LoadLimiter(limit: 4)
    /// Counts the logins and logouts, so what was asked for before one isn't loaded or reported after it.
    @ObservationIgnored private var loadGeneration = 0
    /// Whether the current task reloads because the person asked for it (see `refresh(_:)`).
    @TaskLocal private static var isUserRefresh = false
    /// The build that last told Siri the product names, so each new build does it once, also when no product changed.
    @ObservationIgnored @AppStorage("appShortcutsBuild") private var appShortcutsBuild: String = ""
    private var didUpdateAppShortcuts: Bool {
        get { appShortcutsBuild == Self.appBuild }
        set { appShortcutsBuild = newValue ? Self.appBuild : "" }
    }
    private static let appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

    var logEntries: [OSLogEntryLog] = []
    /// How far reading the log has come, from 0 to 1, while `getLogEntries()` runs; nil otherwise.
    var logLoadingProgress: Double?

    var loadingObjectEntities: Set<ObjectEntities> = Set()
    var loadingAdditionalEntities: Set<AdditionalEntities> = Set()

    /// Product, user and recipe pictures, keyed by `pictureCacheKey`.
    var pictures: [String: Data] = [:]

    var jsonEncoder: JSONEncoder

    var selectedServerProfile: ServerProfile? {
        guard let modelContext = profileModelContext else { return nil }
        guard let selectedServerProfileID = selectedServerProfileID else { return nil }

        let descriptor = FetchDescriptor<ServerProfile>(predicate: #Predicate<ServerProfile> { $0.id == selectedServerProfileID })
        return (try? modelContext.fetch(descriptor))?.first
    }

    /// The server's host name (or the demo server's), to name the server in the settings. Nil when not logged in.
    var serverDisplayName: String? {
        guard isLoggedIn, let urlString = isDemoModus ? demoServerURL : selectedServerProfile?.grocyServerURL else { return nil }
        return URL(string: urlString)?.host() ?? urlString
    }

    /// True when the app only hosts the unit tests. Xcode sets this variable for a hosted test bundle, not for the app
    /// that UI tests launch.
    nonisolated static var isUnitTestHost: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init(modelContext: ModelContext, profileModelContext: ModelContext) {
        self.grocyApi = GrocyApi()
        self.modelContext = modelContext
        self.modelContext.autosaveEnabled = false
        self.profileModelContext = profileModelContext
        self.modelContainers = [modelContext.container, profileModelContext.container]
        self.swiftDataSync = SwiftDataSynchronizer(modelContext: modelContext)
        self.backgroundSync = BackgroundSynchronizer(container: modelContext.container, gate: storeGate)
        self.rememberedLoads = RememberedLoads(storeURL: modelContext.container.configurations.first { !$0.isStoredInMemoryOnly }?.url)
        self.aiCategoryMatcher = nil
        self.jsonEncoder = JSONEncoder()
        self.jsonEncoder.dateEncodingStrategy = .custom({ (date, encoder) in
            // Grocy's local formats, with the cached POSIX formatters instead of a new formatter for every date.
            let format = date.hasTimeComponent ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd"
            var container = encoder.singleValueContainer()
            try container.encode(CachedFormatter.fixedFormatDateFormatter(format).string(from: date))
        })
        self.jsonEncoder.outputFormatting = .prettyPrinted
        startNetworkMonitor()
        if Self.isUnitTestHost {
            // The unit tests share the app's UserDefaults. Logging in to the person's server there would run against
            // test containers that are gone by the time the login reads the profile.
            GrocyLogger.info("Running as unit test host, not logging in")
        } else if isLoggedIn {
            loginTask = Task {
                do {
                    if isDemoModus {
                        try await checkServer(
                            baseURL: demoServerURL,
                            apiKey: "",
                            useHassIngress: false,
                            hassToken: "",
                            isDemoMode: isDemoModus,
                            customHeaders: []
                        )
                    } else if let profile = selectedServerProfile {
                        try await checkServer(
                            baseURL: profile.grocyServerURL,
                            apiKey: profile.grocyAPIKey,
                            useHassIngress: profile.useHassIngress,
                            hassToken: profile.hassToken,
                            isDemoMode: isDemoModus,
                            customHeaders: profile.customHeaders ?? [],
                            trustedCertificateFingerprint: profile.trustedCertificateFingerprint
                        )
                    }
                } catch {
                    GrocyLogger.error("\(error)")
                    // The saved data stays usable. The API is configured anyway, so the server is tried again
                    // and the status says it can't be reached.
                    self.noteConnectionProblem(error)
                }
                self.setUpdateTimer()
            }
        } else {
            GrocyLogger.info("Not logged in")
        }
        if useAppleIntelligence && AppleIntelligenceStatus.isAppleIntelligenceAvailable {
            self.aiCategoryMatcher = AICategoryMatcher()
        }
    }

    /// Waits until the login at launch is done, so the server can be called.
    func waitForLogin() async {
        await loginTask?.value
    }

    func setDemoModus() {
        grocyApi.setLoginData(baseURL: demoServerURL, apiKey: "", customHeaders: [:])
        grocyApi.setTrustedCertificate(fingerprint: nil)
        grocyApi.setTimeoutInterval(timeoutInterval: timeoutInterval)
        isDemoModus = true
        isLoggedIn = true
        self.setUpdateTimer()
        GrocyLogger.info("Switched to demo modus")
    }

    func setLoginModus() async {
        guard let selectedServerProfile else {
            GrocyLogger.info("Not logged in")
            return
        }
        let baseURL = ServerURL.trimmed(selectedServerProfile.grocyServerURL)
        if selectedServerProfile.useHassIngress, let hassAPIPath = getHomeAssistantPathFromIngress(ingressPath: baseURL) {
            await grocyApi.setHassData(hassURL: hassAPIPath, hassToken: selectedServerProfile.hassToken)
        }
        grocyApi.setLoginData(
            baseURL: baseURL,
            apiKey: selectedServerProfile.grocyAPIKey,
            customHeaders: LoginCustomHeader.httpHeaderFields(selectedServerProfile.customHeaders ?? [])
        )
        grocyApi.setTrustedCertificate(fingerprint: selectedServerProfile.trustedCertificateFingerprint)
        grocyApi.setTimeoutInterval(timeoutInterval: timeoutInterval)
        isDemoModus = false
        isLoggedIn = true
        self.setUpdateTimer()
        GrocyLogger.info("Switched to login modus")
    }

    func logout() {
        self.loginTask?.cancel()
        self.loginTask = nil
        self.stopUpdateTimer()
        grocyApi.clearHassData()
        grocyApi.clearLoginData()
        self.deleteAllCachedData()
        // The links to Reminders belong to the shopping lists of this server.
        ReminderStore.shared.unlinkAll()
        isLoggedIn = false
        applySystemLanguage()
        // The watch shows "not signed in" and drops the shopping lists and tasks.
        self.updateWatch()
    }

    func cancelAllURLSessionTasks() {
        grocyApi.cancelAllTasks()
    }

    func stopUpdateTimer() {
        self.refreshTimer?.invalidate()
        self.refreshTimer = nil
    }

    /// Starts the auto reload timer with the current settings, or stops it when auto reload is off (#112).
    func setUpdateTimer() {
        self.stopUpdateTimer()
        if self.autoReload && self.autoReloadInterval != 0 {
            self.refreshTimer =
                Timer
                .scheduledTimer(
                    withTimeInterval: Double(autoReloadInterval),
                    repeats: true,
                    block: { _ in
                        Task {
                            await self.updateData()
                        }
                    }
                )
        }
    }

    func checkServer(
        baseURL: String,
        apiKey: String?,
        useHassIngress: Bool = false,
        hassToken: String = "",
        isDemoMode: Bool,
        customHeaders: [LoginCustomHeader] = [],
        trustedCertificateFingerprint: String? = nil
    ) async throws {
        let baseURL = ServerURL.trimmed(baseURL)
        // Configure the new API completely before swapping it in, so no request runs against a half-configured instance.
        let api = GrocyApi()
        if useHassIngress && !isDemoMode, let hassAPIPath = getHomeAssistantPathFromIngress(ingressPath: baseURL) {
            api.setHassData(hassURL: hassAPIPath, hassToken: hassToken)
        }
        api.setLoginData(
            baseURL: baseURL,
            apiKey: apiKey ?? "",
            customHeaders: LoginCustomHeader.httpHeaderFields(customHeaders)
        )
        api.setTrustedCertificate(fingerprint: isDemoMode ? nil : trustedCertificateFingerprint)
        api.setTimeoutInterval(timeoutInterval: timeoutInterval)
        self.grocyApi = api
        // The server may have changed, so forget what was loaded and the errors from the previous server. What an earlier
        // launch loaded from the same server for the same user stays valid.
        self.resetLoads()
        self.rememberedLoads.setServer(baseURL: baseURL, apiKey: apiKey ?? "")
        self.failedToLoadObjects.removeAll()
        self.resetServerConnection()
        self.failedToLoadAdditionalObjects.removeAll()
        self.failedToLoadErrors.removeAll()
        // Checked before the first request, because Home Assistant Ingress would try to connect its socket first.
        guard ServerURL.webURL(from: baseURL) != nil else { throw APIError.invalidServerURL }
        let systemInfo = try await api.getSystemInfo()
        if !systemInfo.grocyVersion.version.isEmpty {
            GrocyLogger.info(
                "Server check successful. Logging into Grocy Server \(systemInfo.grocyVersion.version) with app version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")."
            )
            self.systemInfo = systemInfo
            self.serverAnswered()
            return
        } else {
            GrocyLogger.error("Selected server doesn't respond.")
            throw APIError.invalidResponse
        }
    }

    func requestData(objects: [ObjectEntities]? = nil, additionalObjects: [AdditionalEntities]? = nil) async {
        // Wait for the automatic login started at launch, then guard against calling the API before it's configured.
        if !grocyApi.isLoggedIn, let loginTask {
            await loginTask.value
        }
        guard grocyApi.isLoggedIn else {
            GrocyLogger.debug("Skipping data request, because the API isn't configured yet.")
            return
        }

        do {
            let requested = ContinuousClock.now
            let generation = loadGeneration
            let timestamp = try await grocyApi.getSystemDBChangedTime()
            let answered = ContinuousClock.now
            serverAnswered()
            if !unsettledLoads.knows(timestamp) {
                await readServerTime(for: timestamp)
            }
            // Meanwhile logged out, in to another server, which has its own timestamp, or the cache was reset.
            guard generation == loadGeneration else {
                if grocyApi.isLoggedIn, !Task.isCancelled {
                    await requestData(objects: objects, additionalObjects: additionalObjects)
                }
                return
            }
            // Also what the views asked for while the server couldn't be used.
            let objects = pendingObjects.isEmpty ? objects : Array(pendingObjects.union(objects ?? []))
            let additionalObjects =
                pendingAdditionalObjects.isEmpty ? additionalObjects : Array(pendingAdditionalObjects.union(additionalObjects ?? []))
            pendingObjects.removeAll()
            pendingAdditionalObjects.removeAll()
            await self.requestDataWithTimeStamp(
                objects: objects,
                additionalObjects: additionalObjects,
                timeStamp: timestamp,
                requested: requested,
                answered: answered
            )
        } catch {
            guard !isCancellation(error) else { return }
            GrocyLogger.error("Getting timestamp failed. Message: \(error)")
            pendingObjects.formUnion(objects ?? [])
            pendingAdditionalObjects.formUnion(additionalObjects ?? [])
            noteConnectionProblem(error)
        }
    }

    /// Asks for the server's time once per new `db-changed-time`. If its second is over, no write can hide in it any more, so
    /// what is loaded from now on is settled at once. Without an answer, the entities are loaded once more later.
    /// Several views ask for their data at once, so they share the request.
    private func readServerTime(for timestamp: SystemDBChangedTime) async {
        if let serverTimeRequest, serverTimeRequest.timeStamp == timestamp {
            await serverTimeRequest.task.value
            return
        }
        let generation = loadGeneration
        let task = Task {
            do {
                let time = try await grocyApi.getSystemTime()
                guard generation == loadGeneration else { return }
                serverClock.update(with: time)
                unsettledLoads.noteServerTime(time.timeLocal, for: timestamp, answered: .now)
            } catch {
                GrocyLogger.warning("Getting the server's time failed. \(error)")
            }
            serverTimeRequest = nil
        }
        serverTimeRequest = (timestamp, task)
        await task.value
    }

    /// Loads the entities whose data may have changed since they were loaded, a few at the same time. `requested` and
    /// `answered` are when `timeStamp` was asked for and when it arrived, to tell whether a write in the same second could
    /// still be missing.
    ///
    /// The answers are decoded and compared with the store in the background; what changed is written on the main actor.
    func requestDataWithTimeStamp(
        objects: [ObjectEntities]? = nil,
        additionalObjects: [AdditionalEntities]? = nil,
        timeStamp: SystemDBChangedTime,
        requested: ContinuousClock.Instant,
        answered: ContinuousClock.Instant
    ) async {
        var seen = Set<LoadedEntity>()
        let entities = ((objects ?? []).map(LoadedEntity.object) + (additionalObjects ?? []).map(LoadedEntity.additional))
            .filter { seen.insert($0).inserted }
        let request = LoadRequest(timeStamp: timeStamp, requested: requested, answered: answered, generation: loadGeneration)
        if Self.isUserRefresh {
            for entity in entities {
                forgetEarlierLaunch(of: entity)
            }
        }
        // Checked first, without a suspension: mostly nothing changed.
        let outdated = entities.filter { runningLoads[$0] != nil || needsLoad($0, for: request) }
            .enumerated()
            .sorted { ($0.element.loadRank, $0.offset) < ($1.element.loadRank, $1.offset) }
            .map(\.element)
        guard !outdated.isEmpty else { return }
        loadProgress.begin(outdated)
        let tasks = outdated.map { entity in
            Task {
                defer { loadProgress.finish(entity) }
                // The request for the volatile stock contains the "due soon" days of the user settings.
                let settings = LoadedEntity.additional(.user_settings)
                if entity == .additional(.volatileStock), outdated.contains(settings) || self.runningLoads[settings] != nil {
                    await self.ensureLoaded(settings, for: request)
                }
                await self.ensureLoaded(entity, for: request)
            }
        }
        await withTaskCancellationHandler {
            for task in tasks {
                await task.value
            }
        } onCancel: {
            for task in tasks {
                task.cancel()
            }
        }
    }

    /// One answer of `db-changed-time` and what it's used for.
    private struct LoadRequest {
        let timeStamp: SystemDBChangedTime
        let requested: ContinuousClock.Instant
        let answered: ContinuousClock.Instant
        /// `loadGeneration` when it was asked for.
        let generation: Int
    }

    /// A load on its way, shared by everyone who asks for the entity meanwhile.
    private final class RunningLoad {
        enum Outcome {
            case loaded, failed, cancelled
        }

        let timeStamp: SystemDBChangedTime
        var task: Task<Outcome, Never>?
        var waiters = 0

        init(timeStamp: SystemDBChangedTime) {
            self.timeStamp = timeStamp
        }
    }

    /// How far the first load of what a list shows is.
    enum FirstLoadState: Equatable {
        case loading, loaded, failed
        case unreachable(ConnectionProblem)
    }

    /// Whether the data of all these entities is there. Until then, a list without objects isn't known to be empty.
    func firstLoadState(objects: [ObjectEntities] = [], additionalObjects: [AdditionalEntities] = []) -> FirstLoadState {
        if loadedEntities.isSuperset(of: objects.map(LoadedEntity.object) + additionalObjects.map(LoadedEntity.additional)) { return .loaded }
        if !failedToLoadObjects.isDisjoint(with: objects) || !failedToLoadAdditionalObjects.isDisjoint(with: additionalObjects) { return .failed }
        if let connectionProblem { return .unreachable(connectionProblem) }
        return .loading
    }

    private func noteLoaded(_ entity: LoadedEntity) {
        // Only when it changes something, as in `setFailed`.
        if !loadedEntities.contains(entity) { loadedEntities.insert(entity) }
    }

    /// Whether the entity has to be loaded for `request`. Data that an earlier launch stored and that is still current is
    /// taken over here.
    private func needsLoad(_ entity: LoadedEntity, for request: LoadRequest) -> Bool {
        let today = serverClock.day()
        // Only if this launch hasn't loaded it yet: after that, a missing timestamp asks for a new load.
        if timeStamp(of: entity) == nil, loadDays[entity] == nil, let remembered = rememberedLoads.load(of: entity),
            remembered.changedTime == request.timeStamp.changedTime, !entity.dependsOnDate || remembered.day == today,
            restoreFromStore(entity)
        {
            setTimeStamp(request.timeStamp, of: entity)
            loadDays[entity] = today
            loadedByEarlierLaunch.insert(entity)
            noteLoaded(entity)
            if remembered.day != today {
                rememberedLoads.remember(RememberedLoad(changedTime: remembered.changedTime, day: today), for: entity)
                // The widget gets the entries of the coming days only, so it needs new ones although nothing changed.
                if entity == .object(.meal_plan) { updateWidgetMealPlan() }
            }
            return false
        }
        guard let cached = timeStamp(of: entity) else { return true }
        if entity.dependsOnDate, loadDays[entity] != today { return true }
        // Loaded after this request asked for the timestamp, for example by another view: nothing it knows of is missing.
        if let start = loadStarts[entity], start >= request.requested { return false }
        return unsettledLoads.needsReload(entity, cached: cached, current: request.timeStamp)
    }

    /// Loads the entity unless it's current, or waits for the load that is already running.
    private func ensureLoaded(_ entity: LoadedEntity, for request: LoadRequest) async {
        while !Task.isCancelled, request.generation == loadGeneration {
            let load: RunningLoad
            if let running = runningLoads[entity] {
                load = running
            } else if needsLoad(entity, for: request) {
                load = startLoad(of: entity, for: request)
            } else {
                return
            }
            switch await outcome(of: load, entity: entity) {
            case .loaded:
                // Its data may be older than what this request asks for, so it's checked again.
                continue
            case .failed:
                if load.timeStamp == request.timeStamp { return }
            case .cancelled:
                return
            }
        }
    }

    /// Waits for a load. It's cancelled when nobody waits for it any more, for example because its view disappeared.
    private func outcome(of load: RunningLoad, entity: LoadedEntity) async -> RunningLoad.Outcome {
        load.waiters += 1
        return await withTaskCancellationHandler {
            await load.task?.value ?? .cancelled
        } onCancel: {
            Task { @MainActor in
                load.waiters -= 1
                guard load.waiters == 0 else { return }
                load.task?.cancel()
                if self.runningLoads[entity] === load { self.runningLoads[entity] = nil }
            }
        }
    }

    private func startLoad(of entity: LoadedEntity, for request: LoadRequest) -> RunningLoad {
        let load = RunningLoad(timeStamp: request.timeStamp)
        runningLoads[entity] = load
        load.task = Task {
            let outcome = await self.runLoad(of: entity, for: request)
            if self.runningLoads[entity] === load { self.runningLoads[entity] = nil }
            return outcome
        }
        return load
    }

    private func runLoad(of entity: LoadedEntity, for request: LoadRequest) async -> RunningLoad.Outcome {
        setLoading(true, entity)
        defer { setLoading(false, entity) }
        do {
            try await loadLimiter.acquire()
            defer { loadLimiter.release() }
            let start = ContinuousClock.now
            // Taken before the request: around midnight, the data then counts as yesterday's and is loaded again.
            let day = serverClock.day()
            switch entity {
            case .object(let object): try await fetchAndSyncObject(object)
            case .additional(let additionalObject): try await fetchAndSyncAdditionalObject(additionalObject)
            }

            // The data is saved now, so its timestamp can be kept.
            setTimeStamp(request.timeStamp, of: entity)
            loadStarts[entity] = start
            loadDays[entity] = day
            loadedByEarlierLaunch.remove(entity)
            noteLoaded(entity)
            unsettledLoads.didLoad(entity, current: request.timeStamp, requested: start, answered: request.answered)
            if unsettledLoads.unsettled.contains(entity) {
                // A write in the same second may be missing, so the next launch has to load it again as well.
                rememberedLoads.forget(entity)
            } else {
                rememberedLoads.remember(RememberedLoad(changedTime: request.timeStamp.changedTime, day: day), for: entity)
            }
            setFailed(false, entity)
            return .loaded
        } catch let error where isCancellation(error) {
            // Not a failure: the next request loads it again (#167).
            GrocyLogger.info("Data request cancelled for \(entity.storageKey)")
            return .cancelled
        } catch {
            // The logout or another server ended this load.
            guard request.generation == loadGeneration else { return .cancelled }
            GrocyLogger.error("Data request failed for \(entity.storageKey). Message: \("\(error)")")
            setFailed(true, entity)
            self.failedToLoadErrors.append(error)
            self.noteConnectionProblem(error)
            return .failed
        }
    }

    /// Runs a reload the person asked for (pull to refresh, the Reload button). It also loads what this launch only took over
    /// from an earlier one, so the person can always get everything on the screen from the server.
    func refresh(_ load: () async -> Void) async {
        await Self.$isUserRefresh.withValue(true) {
            await load()
        }
    }

    private func forgetEarlierLaunch(of entity: LoadedEntity) {
        if loadedByEarlierLaunch.remove(entity) != nil {
            setTimeStamp(nil, of: entity)
        }
        if timeStamp(of: entity) == nil {
            rememberedLoads.forget(entity)
        }
    }

    /// Fills what is read from memory with the stored data of an earlier launch.
    /// - Returns: Whether the data is there. If not, the entity has to be loaded.
    private func restoreFromStore(_ entity: LoadedEntity) -> Bool {
        switch entity {
        case .additional(.user_settings):
            userSettings = try? modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first
            return userSettings != nil
        case .additional(.volatileStock):
            volatileStock = try? modelContext.fetch(FetchDescriptor<VolatileStock>()).first
            return volatileStock != nil
        case .additional(.users):
            users = (try? modelContext.fetch(FetchDescriptor<GrocyUser>())) ?? []
            return !users.isEmpty
        default:
            return true
        }
    }

    /// Ends the running loads and forgets when everything was loaded, because the server or the stored data is another one.
    private func resetLoads() {
        loadGeneration += 1
        for load in runningLoads.values {
            load.task?.cancel()
        }
        runningLoads.removeAll()
        timeStampsObjects.removeAll()
        timeStampsAdditionalObjects.removeAll()
        unsettledLoads.removeAll()
        loadStarts.removeAll()
        loadDays.removeAll()
        loadedByEarlierLaunch.removeAll()
        loadedEntities.removeAll()
        serverClock.reset()
        serverTimeRequest = nil
    }

    private func timeStamp(of entity: LoadedEntity) -> SystemDBChangedTime? {
        switch entity {
        case .object(let object): timeStampsObjects[object]
        case .additional(let additionalObject): timeStampsAdditionalObjects[additionalObject]
        }
    }

    private func setTimeStamp(_ timeStamp: SystemDBChangedTime?, of entity: LoadedEntity) {
        switch entity {
        case .object(let object): timeStampsObjects[object] = timeStamp
        case .additional(let additionalObject): timeStampsAdditionalObjects[additionalObject] = timeStamp
        }
    }

    private func setLoading(_ isLoading: Bool, _ entity: LoadedEntity) {
        switch (entity, isLoading) {
        case (.object(let object), true): loadingObjectEntities.insert(object)
        case (.object(let object), false): loadingObjectEntities.remove(object)
        case (.additional(let additionalObject), true): loadingAdditionalEntities.insert(additionalObject)
        case (.additional(let additionalObject), false): loadingAdditionalEntities.remove(additionalObject)
        }
    }

    private func setFailed(_ failed: Bool, _ entity: LoadedEntity) {
        // Only when it changes something: any change of the set, even without an effect, redraws the lists that read it.
        switch entity {
        case .object(let object):
            guard failedToLoadObjects.contains(object) != failed else { return }
            if failed { failedToLoadObjects.insert(object) } else { failedToLoadObjects.remove(object) }
        case .additional(let additionalObject):
            guard failedToLoadAdditionalObjects.contains(additionalObject) != failed else { return }
            if failed { failedToLoadAdditionalObjects.insert(additionalObject) } else { failedToLoadAdditionalObjects.remove(additionalObject) }
        }
    }

    // MARK: - SwiftData Synchronization Helpers

    /// Asks the server for all objects of an entity. Throws when the load was cancelled while the answer was on its way, so
    /// data of the previous server isn't stored after a logout.
    private func loadObject<T: Codable>(_ object: ObjectEntities) async throws -> T {
        let loaded: T = try await grocyApi.getObject(object: object)
        try Task.checkCancellation()
        return loaded
    }

    /// Loads an answer and brings the store up to date with it. The answer is decoded and compared in the background, so an
    /// answer without changes, and the first one, don't hold up the main thread; only what differs is written here.
    /// - Returns: Whether something changed.
    @discardableResult
    private func loadAndSync<T: SyncedModel & SendableMetatype>(_ type: T.Type, _ entity: LoadedEntity) async throws -> Bool {
        let generation = storeGate.generation
        let data = try await loadData(entity)
        let comparison = try await backgroundSync.compare(type, with: data, generation: generation)
        // Logged out or another server meanwhile: its data must not be stored.
        try checkIsCurrent(generation)
        if swiftDataSync.hasUnsavedChanges(of: type) {
            return try swiftDataSync.syncPersistentCollection(decode([T].self, from: data))
        }
        switch comparison {
        case .unchanged: return false
        case .filled: return true
        case .changed(let changed, let removed):
            try swiftDataSync.apply(changed: decode([T].self, from: changed), removed: removed)
            return true
        }
    }

    /// The same for an object of which there is only one.
    /// - Returns: The object that is stored now.
    private func loadAndSyncSingleton<T: ContentComparable & SendableMetatype>(
        _ type: T.Type,
        _ entity: AdditionalEntities,
        dueSoonDays: Int? = nil
    ) async throws -> T? {
        let generation = storeGate.generation
        let data = try await loadData(.additional(entity), dueSoonDays: dueSoonDays)
        let comparison = try await backgroundSync.compareSingleton(type, with: data, generation: generation)
        try checkIsCurrent(generation)
        if comparison == .unchanged || comparison == .filled, !swiftDataSync.hasUnsavedChanges(of: type),
            let stored = try modelContext.fetch(FetchDescriptor<T>()).first
        {
            return stored
        }
        return try swiftDataSync.syncSingletonModel(type, with: decode(type, from: data))
    }

    private func loadAndSyncStock() async throws {
        let generation = storeGate.generation
        let data = try await loadData(.additional(.stock))
        // At the first load, the stock waits for the products, so the overview doesn't list it without names first. Not later:
        // the new amount after a purchase shouldn't wait for a long list of products.
        if let products = runningLoads[.object(.products)]?.task, try modelContext.fetchCount(FetchDescriptor<MDProduct>()) == 0 {
            _ = await products.value
        }
        try checkIsCurrent(generation)
        let comparison = try await backgroundSync.compareStock(with: data, generation: generation)
        try checkIsCurrent(generation)
        if swiftDataSync.hasUnsavedChanges(of: StockElement.self) {
            try swiftDataSync.syncStockElements(decode([StockElement].self, from: data))
        } else if case .changed(let changed, let removed) = comparison {
            try swiftDataSync.applyStock(changed: decode([StockElement].self, from: changed), removed: removed)
        }
    }

    private func loadData(_ entity: LoadedEntity, dueSoonDays: Int? = nil) async throws -> Data {
        switch entity {
        case .object(let object): try await grocyApi.getObjectData(object: object)
        case .additional(let additional): try await grocyApi.getAdditionalData(additional, dueSoonDays: dueSoonDays)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError.decodingError(error: error)
        }
    }

    /// Throws when the load was cancelled or the stored data was deleted meanwhile.
    private func checkIsCurrent(_ generation: Int) throws {
        try Task.checkCancellation()
        guard generation == storeGate.generation else { throw CancellationError() }
    }

    private func fetchAndSyncObject(_ object: ObjectEntities) async throws {
        switch object {
        case .batteries:
            try await loadAndSync(MDBattery.self, .object(.batteries))
        case .battery_charge_cycles:
            try await loadAndSync(BatteryChargeCycle.self, .object(.battery_charge_cycles))
        case .equipment:
            try await loadAndSync(MDEquipment.self, .object(.equipment))
        case .chores:
            try await loadAndSync(MDChore.self, .object(.chores))
        case .chores_log:
            try await loadAndSync(ChoreLogEntry.self, .object(.chores_log))
        case .meal_plan:
            try await loadAndSync(MealPlanEntry.self, .object(.meal_plan))
            self.updateWidgetMealPlan()
        case .meal_plan_sections:
            try await loadAndSync(MDMealPlanSection.self, .object(.meal_plan_sections))
            self.updateWidgetMealPlan()
        case .locations:
            try await loadAndSync(MDLocation.self, .object(.locations))
        case .product_barcodes:
            try await loadAndSync(MDProductBarcode.self, .object(.product_barcodes))
        case .product_groups:
            try await loadAndSync(MDProductGroup.self, .object(.product_groups))
        case .products:
            let changed = try await loadAndSync(MDProduct.self, .object(.products))
            // Stock may have been synced before the products, so link it now.
            let generation = storeGate.generation
            let unlinked = try await backgroundSync.productIDsOfUnlinkedStock()
            try checkIsCurrent(generation)
            try swiftDataSync.linkStockElementsToProducts(productIDs: unlinked)
            self.updateWidgetShoppingList()
            // Siri's phrases name the products, so tell the system about the new names.
            // That reads all products again, so only when they changed or the app is new.
            if changed || !didUpdateAppShortcuts {
                didUpdateAppShortcuts = true
                GrocyAppShortcuts.updateAppShortcutParameters()
            }
        case .quantity_unit_conversions:
            try await loadAndSync(MDQuantityUnitConversion.self, .object(.quantity_unit_conversions))
        case .recipes:
            try await loadAndSync(Recipe.self, .object(.recipes))
            // The meal plan widget shows the recipes' names.
            self.updateWidgetMealPlan()
        case .recipes_nestings:
            try await loadAndSync(RecipeNesting.self, .object(.recipes_nestings))
        case .recipes_pos:
            try await loadAndSync(RecipePos.self, .object(.recipes_pos))
        case .recipes_pos_resolved:
            try await loadAndSync(RecipePosResolvedElement.self, .object(.recipes_pos_resolved))
        case .quantity_units:
            try await loadAndSync(MDQuantityUnit.self, .object(.quantity_units))
            self.updateWidgetShoppingList()
        case .shopping_list:
            try await loadAndSync(ShoppingListItem.self, .object(.shopping_list))
            self.updateWidgetShoppingList()
            ReminderStore.shared.syncAutomaticallyIfEnabled(grocyVM: self, only: .shoppingList)
        case .shopping_lists:
            try await loadAndSync(ShoppingListDescription.self, .object(.shopping_lists))
            self.updateWidgetShoppingList()
        case .shopping_locations:
            try await loadAndSync(MDStore.self, .object(.shopping_locations))
        // Userfields and user entities are only kept in memory.
        case .userfields:
            self.mdUserFields = try await loadObject(object)
        case .userentities:
            self.mdUserEntities = try await loadObject(object)
        case .userobjects:
            self.mdUserObjects = try await loadObject(object)
        case .stock:
            try await loadAndSync(StockEntry.self, .object(.stock))
        case .stock_log:
            try await loadAndSync(StockJournalEntry.self, .object(.stock_log))
        case .stock_current_locations:
            try await loadAndSync(StockLocation.self, .object(.stock_current_locations))
        case .products_last_purchased:
            let loaded: ProductsLastPurchased = try await loadObject(object)
            // Only when they changed: setting them redraws the whole stock overview.
            if self.productsLastPurchased != loaded { self.productsLastPurchased = loaded }
        case .products_average_price:
            let loaded: ProductsAveragePrice = try await loadObject(object)
            // Only when they changed: setting them redraws the whole stock overview.
            if self.productsAveragePrice != loaded { self.productsAveragePrice = loaded }
        case .tasks:
            try await loadAndSync(GrocyTask.self, .object(.tasks))
            self.updateWidgetTasks()
            ReminderStore.shared.syncAutomaticallyIfEnabled(grocyVM: self, only: .tasks)
        case .task_categories:
            try await loadAndSync(MDTaskCategory.self, .object(.task_categories))
        }
    }

    private func fetchAndSyncAdditionalObject(_ additionalObject: AdditionalEntities) async throws {
        switch additionalObject {
        case .current_user:
            let loaded = try await grocyApi.getUser().first
            try Task.checkCancellation()
            self.currentUser = loaded
            self.updateWidgetChores()
            self.updateWidgetTasks()

        case .batteries:
            try await loadAndSync(Battery.self, .additional(.batteries))
            self.updateWidgetBatteries()
        case .chores:
            try await loadAndSync(Chore.self, .additional(.chores))
            self.updateWidgetChores()
            ReminderStore.shared.syncAutomaticallyIfEnabled(grocyVM: self, only: .chores)

        case .stock:
            try await loadAndSyncStock()

        case .system_config:
            self.systemConfig = try await loadAndSyncSingleton(SystemConfig.self, .system_config)
            applyServerLanguage()

        case .system_db_changed_time:
            let loaded = try await grocyApi.getSystemDBChangedTime()
            try Task.checkCancellation()
            self.systemDBChangedTime = loaded

        case .system_info:
            let loaded = try await grocyApi.getSystemInfo()
            try Task.checkCancellation()
            self.systemInfo = loaded

        case .user_settings:
            self.userSettings = try await loadAndSyncSingleton(GrocyUserSettings.self, .user_settings)
            self.updateWidgetChores()
            self.updateWidgetTasks()
            self.updateWidgetBatteries()
            // The meal plan widget uses the meal plan's calendar color.
            self.updateWidgetMealPlan()
            // "Round up" changes how the shopping list widget shows its amounts.
            self.updateWidgetShoppingList()

        case .recipeFulfillments:
            try await loadAndSync(RecipeFulfilment.self, .additional(.recipeFulfillments))

        case .users:
            try await loadAndSync(GrocyUser.self, .additional(.users))
            self.users = try modelContext.fetch(FetchDescriptor<GrocyUser>())

        case .volatileStock:
            let userSettingsFetch = FetchDescriptor<GrocyUserSettings>()
            let dueSoonDays = try modelContext.fetch(userSettingsFetch).first?.stockDueSoonDays ?? self.userSettings?.stockDueSoonDays ?? 5
            self.volatileStock = try await loadAndSyncSingleton(VolatileStock.self, .volatileStock, dueSoonDays: dueSoonDays)
            self.updateWidgetSummary()
        }
    }

    // MARK: - Server connection

    /// Watches the network, so going offline shows at once, and coming back online checks the server again.
    private func startNetworkMonitor() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in
                await self?.networkChanged(isOnline: isOnline)
            }
        }
        networkMonitor.start(queue: .global(qos: .utility))
    }

    private func networkChanged(isOnline: Bool) async {
        if !isOnline {
            if grocyApi.isLoggedIn {
                connectionProblem = .offline
            }
        } else if connectionProblem != nil {
            await checkServerConnection()
        }
    }

    /// Switches the app's language to the server's (`LOCALE`, the user's language in Grocy), when it follows the server.
    func applyServerLanguage() {
        guard AppLanguage.mode() == .server, let serverLocale = systemConfig?.locale, !serverLocale.isEmpty else { return }
        setAppLanguage(AppLanguage.tag(forGrocyLocale: serverLocale), reason: "the server's language \(serverLocale)")
    }

    /// Switches the app's language to the system's, when it follows the system, or follows the server and there is none
    /// (before the login and after the logout). Called when the app becomes active, as the system's language may have changed.
    func applySystemLanguage() {
        let mode = AppLanguage.mode()
        guard mode == .system || (mode == .server && !isLoggedIn) else { return }
        setAppLanguage(AppLanguage.systemLanguageTag(), reason: "the system's language")
    }

    private func setAppLanguage(_ tag: String, reason: String) {
        guard tag != localizationKey else { return }
        GrocyLogger.info("Switching the app language to \(reason) (\(tag)).")
        localizationKey = tag
        WidgetSharedStore.saveLocalization(tag)
    }

    /// Asks the server when its data last changed, the smallest request there is, to find out whether it can be used.
    /// Called when the app becomes active (so an outage shows even before the next list loads), by the status's button,
    /// by the automatic retries and when the network comes back.
    ///
    /// When the server answers after a problem, it reloads what changed meanwhile, what failed, and what the views
    /// asked for while it couldn't be used.
    func checkServerConnection() async {
        guard grocyApi.isLoggedIn, !isCheckingServer else { return }
        isCheckingServer = true
        defer { isCheckingServer = false }
        let hadProblem = connectionProblem != nil
        do {
            _ = try await grocyApi.getSystemDBChangedTime()
        } catch {
            guard !isCancellation(error) else { return }
            GrocyLogger.error("Server check failed. Message: \(error)")
            noteConnectionProblem(error)
            return
        }
        serverAnswered()
        if hadProblem {
            // The server may have been down since the launch, so its version wasn't loaded yet.
            if systemInfo == nil {
                systemInfo = try? await grocyApi.getSystemInfo()
            }
            failedToLoadErrors = []
            await requestData(
                objects: Array(Set(timeStampsObjects.keys).union(failedToLoadObjects)),
                additionalObjects: Array(Set(timeStampsAdditionalObjects.keys).union(failedToLoadAdditionalObjects))
            )
        }
    }

    private func serverAnswered() {
        lastServerContact = .now
        if connectionProblem != nil { connectionProblem = nil }
    }

    private func noteConnectionProblem(_ error: Error) {
        if let problem = ConnectionProblem(error: error) {
            connectionProblem = problem
            scheduleConnectionRetry()
        }
    }

    /// Every 30 seconds while the server can't be used. Without network, the network monitor tries instead,
    /// as soon as it's back.
    private func scheduleConnectionRetry() {
        guard connectionRetryTask == nil else { return }
        connectionRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled, let problem = self.connectionProblem else { break }
                if problem != .offline {
                    await self.checkServerConnection()
                }
            }
            // Not cancelled when the server answers: the reload after the problem runs in this task.
            // A cancelled task was already replaced by `resetServerConnection()`.
            if !Task.isCancelled {
                self?.connectionRetryTask = nil
            }
        }
    }

    /// A new server, or no server: forgets the problem and what was waiting for the old server.
    private func resetServerConnection() {
        connectionRetryTask?.cancel()
        connectionRetryTask = nil
        pendingObjects.removeAll()
        pendingAdditionalObjects.removeAll()
        connectionProblem = nil
        lastServerContact = nil
    }

    func retryFailedRequests() async {
        self.failedToLoadErrors = []
        await self.requestData(objects: Array(failedToLoadObjects), additionalObjects: Array(failedToLoadAdditionalObjects))
    }

    func updateData() async {
        GrocyLogger.debug("Update triggered")
        await self.requestData(objects: Array(self.timeStampsObjects.keys), additionalObjects: Array(self.timeStampsAdditionalObjects.keys))
    }

    /// Deletes the stored data and loads it again. The Mac's settings are a window of their own, so the lists behind it stay
    /// open and wouldn't ask for their data until the next visit.
    func resetCache() async {
        let entities = Set(timeStampsObjects.keys.map(LoadedEntity.object) + timeStampsAdditionalObjects.keys.map(LoadedEntity.additional))
            .union(runningLoads.keys)
        deleteAllCachedData()
        // Without it, the features that depend on the server's version are turned off.
        systemInfo = try? await grocyApi.getSystemInfo()
        await requestData(
            objects: entities.compactMap { if case .object(let object) = $0 { object } else { nil } },
            additionalObjects: entities.compactMap { if case .additional(let additional) = $0 { additional } else { nil } }
        )
    }

    func deleteAllCachedData() {
        // First, so a save in the background can't bring data back after the deletion.
        self.storeGate.startNewGeneration()
        self.quickScanSession.reset()
        self.systemInfo = nil
        self.systemDBChangedTime = nil
        self.systemConfig = nil
        self.userSettings = nil

        self.users = []
        self.currentUser = nil
        self.isCurrentUserAdmin = nil
        self.volatileStock = nil

        self.mdUserFields = []
        self.mdUserEntities = []
        self.mdUserObjects = []
        self.productsLastPurchased = []
        self.productsAveragePrice = []

        self.stockProductDetails = [:]
        self.stockProductLocations = [:]
        self.stockProductEntries = [:]
        self.stockProductPriceHistories = [:]
        self.choreDetails = [:]

        self.lastStockActions = []

        self.resetLoads()
        self.rememberedLoads.removeAll()

        self.failedToLoadObjects.removeAll()
        self.resetServerConnection()
        self.failedToLoadAdditionalObjects.removeAll()
        self.failedToLoadErrors.removeAll()

        self.pictures.removeAll()

        do {
            for modelType in Grocy_MobileApp.mainModelTypes {
                try deleteAllObjects(of: modelType)
            }
            // Autosave is off, so the deletions only reach the store with an explicit save.
            try self.modelContext.save()
        } catch {
            self.modelContext.rollback()
            GrocyLogger.error("Deleting the cached data failed. \(error)")
        }

        WidgetStockSummary.clear()
        WidgetSharedStore.remove(forKey: WidgetSharedStore.shoppingListKey)
        widgetShoppingLists = nil
        WidgetSharedStore.remove(forKey: WidgetSharedStore.choresKey)
        WidgetSharedStore.remove(forKey: WidgetSharedStore.tasksKey)
        WidgetSharedStore.remove(forKey: WidgetSharedStore.batteriesKey)
        WidgetSharedStore.remove(forKey: WidgetSharedStore.mealPlanKey)
        WidgetSharedStore.remove(forKey: WidgetSharedStore.calendarKey)
        WidgetSharedStore.removePendingActions()
        WidgetCenter.shared.reloadAllTimelines()

        GrocyLogger.info("Deleted all cached data from the viewmodel.")
    }

    private func deleteAllObjects<T: PersistentModel>(of modelType: T.Type) throws {
        try self.modelContext.delete(model: modelType)
    }

    /// Writes the counts shown by the widget to the App Group and reloads the widget.
    private func updateWidgetSummary() {
        guard let volatileStock else { return }
        WidgetStockSummary(
            dueSoon: volatileStock.dueProducts.count,
            overdue: volatileStock.overdueProducts.count,
            expired: volatileStock.expiredProducts.count,
            belowMinStock: volatileStock.missingProducts.count,
            updated: Date()
        ).save()
        WidgetSharedStore.saveLocalization(localizationKey)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetStockSummary.widgetKind)
        // Each stock sync is followed by a volatile stock sync, so the calendar's products are updated here.
        scheduleWidgetCalendarUpdate()
    }

    /// Writes the undone shopping list items to the App Group and reloads the shopping list widget. Several entities belong to
    /// it, so it's called several times per sync, and only writes when the items are different.
    private func updateWidgetShoppingList() {
        do {
            let descriptions = try modelContext.fetch(FetchDescriptor<ShoppingListDescription>(sortBy: [SortDescriptor(\.id)]))
            let items = try modelContext.fetch(FetchDescriptor<ShoppingListItem>(predicate: #Predicate { $0.done == false }))
            // Only the products on the lists: this runs several times per sync, and fetching all products was the main cost.
            let productIDs = Array(Set(items.compactMap(\.productID)))
            let listedProducts = try modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { productIDs.contains($0.id) }))
            let products = Dictionary(listedProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let quantityUnits = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDQuantityUnit>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let roundUp = try modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first?.shoppingListRoundUp ?? false
            let conversions = try modelContext.fetch(FetchDescriptor<MDQuantityUnitConversion>())

            let lists = descriptions.map { (description: ShoppingListDescription) -> WidgetShoppingListSummary.List in
                let listItems =
                    items
                    .filter { $0.shoppingListID == description.id }
                    .map { (item: ShoppingListItem) -> WidgetShoppingListSummary.Item in
                        let product = item.productID.flatMap { products[$0] }
                        let name = product?.name ?? item.note
                        let displayAmount = item.displayAmount(roundUp: roundUp, product: product, conversions: conversions)
                        var amount = displayAmount.formattedAmount
                        if let quantityUnit = item.quID.flatMap({ quantityUnits[$0] }) {
                            amount += " \(quantityUnit.getName(amount: displayAmount))"
                        }
                        return WidgetShoppingListSummary.Item(id: item.id, name: name, amount: amount)
                    }
                    .sorted { (first: WidgetShoppingListSummary.Item, second: WidgetShoppingListSummary.Item) in
                        first.name.localizedStandardCompare(second.name) == .orderedAscending
                    }
                return WidgetShoppingListSummary.List(id: description.id, name: description.name, items: listItems)
            }

            // Compared with what the widget has, not with what the sync changed: an item ticked off in the app is already
            // ticked off in the store when the server's answer arrives.
            guard lists != widgetShoppingLists else { return }
            widgetShoppingLists = lists
            WidgetSharedStore.save(WidgetShoppingListSummary(lists: lists, updated: Date()), forKey: WidgetSharedStore.shoppingListKey)
            WidgetSharedStore.saveLocalization(localizationKey)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.shoppingListKind)
            #if os(iOS)
                ControlCenter.shared.reloadControls(ofKind: WidgetSharedStore.shoppingListControlKind)
            #endif
            self.updateWatch()
        } catch {
            GrocyLogger.error("Updating the shopping list widget failed. \(error)")
        }
    }

    /// Sends the shopping lists, tasks and chores the widgets show to the Watch app.
    private func updateWatch() {
        #if os(iOS)
            WatchSync.shared.sendSnapshot()
        #endif
    }

    /// Writes the chores with their next due date to the App Group and reloads the chores widget.
    private func updateWidgetChores() {
        do {
            let chores = try modelContext.fetch(FetchDescriptor<Chore>())
            let dueSoonDays = try modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first?.choresDueSoonDays ?? 5
            let currentUserID = self.currentUser?.id
            let items = chores.map { chore in
                WidgetDueSummary.Item(
                    id: chore.choreID,
                    name: chore.choreName,
                    dueDate: chore.nextEstimatedExecutionTime,
                    assignedToMe: currentUserID != nil && chore.nextExecutionAssignedToUserID == currentUserID
                )
            }
            WidgetSharedStore.save(WidgetDueSummary(items: items, dueSoonDays: dueSoonDays, updated: Date()), forKey: WidgetSharedStore.choresKey)
            WidgetSharedStore.saveLocalization(localizationKey)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.choresKind)
            self.scheduleWidgetCalendarUpdate()
            self.updateWatch()
        } catch {
            GrocyLogger.error("Updating the chores widget failed. \(error)")
        }
    }

    /// Writes the tasks that aren't done to the App Group and reloads the tasks widget.
    private func updateWidgetTasks() {
        do {
            let tasks = try modelContext.fetch(FetchDescriptor<GrocyTask>(predicate: #Predicate { $0.done == false }))
            let dueSoonDays = try modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first?.tasksDueSoonDays ?? 5
            let currentUserID = self.currentUser?.id
            let items = tasks.map { task in
                WidgetDueSummary.Item(
                    id: task.id,
                    name: task.name,
                    dueDate: task.dueDate,
                    assignedToMe: currentUserID != nil && task.assignedToUserID == currentUserID
                )
            }
            WidgetSharedStore.save(WidgetDueSummary(items: items, dueSoonDays: dueSoonDays, updated: Date()), forKey: WidgetSharedStore.tasksKey)
            WidgetSharedStore.saveLocalization(localizationKey)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.tasksKind)
            self.scheduleWidgetCalendarUpdate()
            self.updateWatch()
        } catch {
            GrocyLogger.error("Updating the tasks widget failed. \(error)")
        }
    }

    /// Writes the batteries with their next charge to the App Group and reloads the batteries widget.
    private func updateWidgetBatteries() {
        do {
            let batteries = try modelContext.fetch(FetchDescriptor<Battery>())
            let dueSoonDays = try modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first?.batteriesDueSoonDays ?? 5
            let items = batteries.map { battery in
                WidgetDueSummary.Item(
                    id: battery.batteryID,
                    name: battery.batteryName,
                    dueDate: battery.nextEstimatedChargeTime,
                    // Batteries aren't assigned to anyone, so the widget's "Only assigned to me" keeps them.
                    assignedToMe: true
                )
            }
            WidgetSharedStore.save(WidgetDueSummary(items: items, dueSoonDays: dueSoonDays, updated: Date()), forKey: WidgetSharedStore.batteriesKey)
            WidgetSharedStore.saveLocalization(localizationKey)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.batteriesKind)
            self.scheduleWidgetCalendarUpdate()
        } catch {
            GrocyLogger.error("Updating the batteries widget failed. \(error)")
        }
    }

    /// How many days ahead the calendar widget gets events. Overdue events are always included.
    /// Six weeks, so the widget's month grid has the dots of the whole month.
    private static let calendarWidgetDays = 42

    /// Updates the calendar widget half a second after the last call, so a sync of several entities writes it once.
    private func scheduleWidgetCalendarUpdate() {
        widgetCalendarTask?.cancel()
        // Weak, so a pending update doesn't keep a view model alive that nobody uses any more.
        widgetCalendarTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.updateWidgetCalendar()
        }
    }

    /// Writes the calendar's events (the same as `CalendarView`'s) to the App Group and reloads the calendar widget.
    private func updateWidgetCalendar() {
        do {
            let systemConfig = try modelContext.fetch(FetchDescriptor<SystemConfig>()).first
            let userSettings = try modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first
            let calendar = MealPlanNames.calendar(
                mealPlanFirstDayOfWeek: nil,
                calendarFirstDayOfWeek: systemConfig?.calendarFirstDayOfWeek,
                locale: Locale(identifier: localizationKey)
            )
            let today = calendar.startOfDay(for: Date())
            let end = calendar.date(byAdding: .day, value: Self.calendarWidgetDays, to: today) ?? today
            let mealPlan = try modelContext.fetch(FetchDescriptor<MealPlanEntry>(predicate: #Predicate { $0.day >= today && $0.day < end }))
            let mealPlanProductIDs = mealPlan.compactMap(\.productID)
            let distantFuture = Date.distantFuture
            let events = CalendarEvent.events(
                // Only what is due in these days: a household can have thousands of products.
                stock: try modelContext.fetch(
                    FetchDescriptor<StockElement>(predicate: #Predicate { $0.amount > 0 && ($0.bestBeforeDate ?? distantFuture) < end })
                ),
                tasks: try modelContext.fetch(FetchDescriptor<GrocyTask>(predicate: #Predicate { $0.done == false })),
                chores: try modelContext.fetch(FetchDescriptor<Chore>()),
                batteries: try modelContext.fetch(FetchDescriptor<Battery>()),
                mealPlan: mealPlan,
                mealPlanSections: try modelContext.fetch(FetchDescriptor<MDMealPlanSection>()),
                recipes: try modelContext.fetch(FetchDescriptor<Recipe>()),
                mdProducts: try modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { mealPlanProductIDs.contains($0.id) })),
                users: try modelContext.fetch(FetchDescriptor<GrocyUser>()),
                systemConfig: systemConfig,
                showsChoreAssignments: GrocyFeatures(systemConfig).choreAssignments,
                calendar: calendar
            )
            let widgetEvents =
                events
                .filter { $0.start < end }
                .compactMap { event -> WidgetCalendarSummary.Event? in
                    guard let kind = WidgetCalendarSummary.Kind(rawValue: event.kind.rawValue) else { return nil }
                    return WidgetCalendarSummary.Event(
                        id: event.id,
                        kind: kind,
                        title: event.title,
                        detail: event.detail,
                        start: event.start,
                        isAllDay: event.isAllDay,
                        colorHex: event.kind.colorSetting(in: userSettings)
                    )
                }
            // Sorted like a calendar's day: all-day entries first, then by time.
            let sortedEvents = widgetEvents.sorted { lhs, rhs in
                let lhsDay = calendar.startOfDay(for: lhs.start)
                let rhsDay = calendar.startOfDay(for: rhs.start)
                if lhsDay != rhsDay { return lhsDay < rhsDay }
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            WidgetSharedStore.save(
                WidgetCalendarSummary(events: sortedEvents, updated: Date(), firstWeekday: calendar.firstWeekday),
                forKey: WidgetSharedStore.calendarKey
            )
            WidgetSharedStore.saveLocalization(localizationKey)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.calendarKind)
        } catch {
            GrocyLogger.error("Updating the calendar widget failed. \(error)")
        }
    }

    /// How many days of the meal plan the widget gets, so it can move on at midnight without the app.
    private static let mealPlanWidgetDays = 7

    /// Writes the meal plan of today and the coming days to the App Group and reloads the meal plan widget.
    private func updateWidgetMealPlan() {
        let entries = mealPlanWidgetEntries(from: Date(), days: Self.mealPlanWidgetDays)
        let colorHex = (try? modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first)?.calendarColorMealPlan
        WidgetSharedStore.save(
            WidgetMealPlanSummary(entries: entries, updated: Date(), colorHex: colorHex),
            forKey: WidgetSharedStore.mealPlanKey
        )
        WidgetSharedStore.saveLocalization(localizationKey)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedStore.mealPlanKind)
        scheduleWidgetCalendarUpdate()
    }

    /// The meal plan entries of `days` days from the day of `date`, with their names, in the meal plan's order.
    /// Used by the meal plan widget and Siri.
    func mealPlanWidgetEntries(from date: Date, days: Int) -> [WidgetMealPlanSummary.Entry] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: days, to: start) ?? start
        do {
            let entries = try modelContext.fetch(FetchDescriptor<MealPlanEntry>(predicate: #Predicate { $0.day >= start && $0.day < end }))
            guard !entries.isEmpty else { return [] }
            let sections = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDMealPlanSection>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let recipeIDs = Array(Set(entries.compactMap(\.recipeID)))
            let recipes = Dictionary(
                try modelContext.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { recipeIDs.contains($0.id) })).map { ($0.id, $0.name) },
                uniquingKeysWith: { first, _ in first }
            )
            let productIDs = Array(Set(entries.compactMap(\.productID)))
            let products = Dictionary(
                try modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { productIDs.contains($0.id) })).map { ($0.id, $0.name) },
                uniquingKeysWith: { first, _ in first }
            )
            return entries.map { entry in
                let title: String =
                    switch entry.type {
                    case .recipe: entry.recipeID.flatMap { recipes[$0] } ?? ""
                    case .product: entry.productID.flatMap { products[$0] } ?? ""
                    case .note: entry.note
                    }
                let section = sections[entry.sectionID]
                return WidgetMealPlanSummary.Entry(
                    id: entry.id,
                    day: calendar.startOfDay(for: entry.day),
                    title: title,
                    section: section?.name ?? "",
                    sectionOrder: section?.sortNumber ?? 0,
                    isRecipe: entry.type == .recipe,
                    done: entry.done
                )
            }
            .sorted { ($0.day, $0.sectionOrder, $0.id) < ($1.day, $1.sectionOrder, $1.id) }
        } catch {
            GrocyLogger.error("Reading the meal plan for the widget failed. \(error)")
            return []
        }
    }

    /// Reads the app's log entries of the last hour. The store can't count its entries in advance, so the progress
    /// (`logLoadingProgress`) is how far the entries read so far reach into that hour.
    func getLogEntries() async {
        logLoadingProgress = 0
        await Task.detached {
            do {
                let logStore = try OSLogStore(scope: .currentProcessIdentifier)
                let start = Date().addingTimeInterval(-3600)
                let duration = Date().timeIntervalSince(start)
                let allEntries = try logStore.getEntries(at: logStore.position(date: start))
                var filtered: [OSLogEntryLog] = []
                var reportedProgress = 0.0
                for entry in allEntries {
                    if let logEntry = entry as? OSLogEntryLog, logEntry.subsystem == "georgappdev.Grocy" {
                        filtered.append(logEntry)
                    }
                    // Reported in steps of a percent, so the main actor isn't asked for every entry.
                    let progress = min(max(entry.date.timeIntervalSince(start) / duration, 0), 1)
                    if progress - reportedProgress >= 0.01 {
                        reportedProgress = progress
                        await MainActor.run {
                            self.logLoadingProgress = progress
                        }
                    }
                }
                let entries = filtered
                await MainActor.run {
                    self.logEntries = entries
                }
            } catch {
                await MainActor.run {
                    GrocyLogger.error("Error getting log entries")
                }
            }
        }.value
        logLoadingProgress = nil
    }

    //MARK: - SYSTEM
    func getCurrencySymbol() -> String {
        let locale = NSLocale(localeIdentifier: localizationKey)
        return locale.displayName(forKey: NSLocale.Key.currencySymbol, value: self.systemConfig?.currency ?? "CURRENCY") ?? "CURRENCY"
    }

    func getFormattedCurrency(amount: Double) -> String {
        let currencyFormatter = CachedFormatter.currencyFormatter(currencyCode: systemConfig?.currency, localizationKey: localizationKey)
        let formattedString = currencyFormatter.string(from: NSNumber(value: amount))
        return formattedString ?? amount.formattedAmount
    }

    // MARK: - USER MANAGEMENT
    func postUser(user: GrocyUserPOST) async throws {
        let jsonUser = try jsonEncoder.encode(user)
        try await grocyApi.postUser(user: jsonUser)
    }

    func putUser(id: Int, user: GrocyUserPOST) async throws {
        let jsonUser = try jsonEncoder.encode(user)
        try await grocyApi.putUserWithID(id: id, user: jsonUser)
    }

    func deleteUser(id: Int) async throws {
        try await grocyApi.deleteUserWithID(id: id)
    }

    /// All of Grocy's permissions, as a tree through `parent`.
    func getPermissionHierarchy() async throws -> GrocyPermissions {
        try await grocyApi.getPermissionHierarchy()
    }

    /// The IDs of the permissions assigned to a user (not the ones it inherits from them).
    func getUserPermissionIDs(userID: Int) async throws -> Set<Int> {
        Set(try await grocyApi.getUserPermissions(id: userID).map(\.permissionID))
    }

    /// Replaces all permissions of a user. Needs the ADMIN permission; in demo mode Grocy keeps ADMIN for everyone.
    func putUserPermissions(userID: Int, permissionIDs: Set<Int>) async throws {
        let content = try jsonEncoder.encode(GrocyUserPermissionsPUT(permissions: permissionIDs.sorted()))
        try await grocyApi.putUserPermissions(id: userID, content: content)
    }

    /// Finds out whether the logged-in user is an admin (sets `isCurrentUserAdmin`).
    ///
    /// Grocy has no endpoint for one's own permissions, and only admins may read permissions at all,
    /// so reading one's own permissions is the check: the server answers everyone else with an error message.
    /// A failure without an answer (offline) leaves the last known value.
    func checkCurrentUserIsAdmin() async {
        if currentUser == nil {
            await requestData(additionalObjects: [.current_user])
        }
        guard let currentUser else { return }
        do {
            _ = try await grocyApi.getUserPermissions(id: currentUser.id)
            isCurrentUserAdmin = true
        } catch let error as APIError {
            if case .errorString = error {
                isCurrentUserAdmin = false
            } else {
                GrocyLogger.warning("Checking the permissions of the current user failed. \(error)")
            }
        } catch {
            if !isCancellation(error) {
                GrocyLogger.warning("Checking the permissions of the current user failed. \(error)")
            }
        }
    }

    /// Reloads the users after a change, also when it happened in the same second as the last sync
    /// (Grocy's `db-changed-time` has one-second resolution).
    /// The list of all users needs the USERS_READ permission, so editing only oneself reloads just the current user.
    func reloadUsers(includingAllUsers: Bool = true) async {
        var entities: [AdditionalEntities] = [.current_user]
        if includingAllUsers {
            entities.append(.users)
        }
        for entity in entities {
            timeStampsAdditionalObjects[entity] = nil
        }
        await requestData(additionalObjects: entities)
    }

    /// The ID of a user, read from the server: creating a user doesn't return it.
    func userID(username: String) async throws -> Int? {
        try await grocyApi.getUsers().first(where: { $0.username == username })?.id
    }

    /// Uploads a user picture under its file name (not yet encoded).
    func uploadUserPicture(jpegData: Data, fileName: String) async throws {
        try await grocyApi.putFileData(fileData: jpegData, fileName: Data(fileName.utf8).base64EncodedString(), groupName: PictureType.userPictures.rawValue)
    }

    /// Deletes a user picture by its file name (not yet encoded).
    func deleteUserPicture(fileName: String) async throws {
        try await grocyApi.deleteFile(fileName: Data(fileName.utf8).base64EncodedString(), groupName: PictureType.userPictures.rawValue)
        pictures[Self.pictureCacheKey(.userPictures, fileName: Data(fileName.utf8).base64EncodedString())] = nil
    }

    func getNewUserID() -> Int {
        let ints = self.users.map { $0.id }
        var startvar = 0
        while ints.contains(startvar) { startvar += 1 }
        return startvar
    }

    // MARK: - Calendar

    /// Grocy's public iCal feed of the calendar, with its secret (the same link as "Share/Integrate calendar (iCal)" in
    /// the web app).
    func getCalendarSharingLink() async throws -> URL {
        let link = try await grocyApi.getCalendarSharingLink()
        guard let url = URL(string: link.url) else { throw APIError.internalError }
        return url
    }

    // MARK: - Current user
    func getUserSettingsEntry<T: Codable>(settingKey: String) async throws -> T {
        return try await grocyApi.getUserSettingKey(settingKey: settingKey)
    }

    func putUserSettingsEntry<T: Codable>(settingKey: String, content: T) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.putUserSettingKey(settingKey: settingKey, content: jsonContent)
    }

    // MARK: - Stock management
    func requestStockInfo(stockModeGet: StockProductGet, productID: Int, queries: [String]? = nil) async {
        do {
            switch stockModeGet {
            case .details:
                let stockDetails: StockProductDetails = try await grocyApi.getStockProductInfo(stockModeGet: .details, productID: productID, queries: queries)
                self.stockProductDetails[productID] = stockDetails
                let fetchDescriptor = FetchDescriptor<StockProductDetails>(
                    predicate: #Predicate { details in
                        details.productID == productID
                    }
                )
                if let existingObject = try modelContext.fetch(fetchDescriptor).first {
                    self.modelContext.delete(existingObject)
                }
                stockDetails.quantityUnitStock = try modelContext.fetch(
                    FetchDescriptor<MDQuantityUnit>(
                        predicate: #Predicate { qu in
                            qu.id == stockDetails.quantityUnitStockID
                        }
                    )
                ).first
                stockDetails.location = try modelContext.fetch(
                    FetchDescriptor<MDLocation>(
                        predicate: #Predicate { location in
                            location.id == stockDetails.locationID
                        }
                    )
                ).first
                self.modelContext.insert(stockDetails)
                try self.modelContext.save()
            case .locations:
                let stockLocations: StockLocations = try await grocyApi.getStockProductInfo(stockModeGet: .locations, productID: productID, queries: queries)
                self.stockProductLocations[productID] = stockLocations
                // Only this product's locations: the others aren't in the answer, and syncing all would delete them.
                try swiftDataSync.syncPersistentCollection(stockLocations, scope: #Predicate<StockLocation> { $0.productID == productID })

            case .entries:
                let stockEntries: StockEntries = try await grocyApi.getStockProductInfo(stockModeGet: .entries, productID: productID, queries: queries)
                self.stockProductEntries[productID] = stockEntries
                // Only the entries of this product (and its sub-products, when asked for): syncing all stock entries would
                // delete every other product's entries until the stock changes on the server.
                let productIDs = try stockEntriesScope(
                    productID: productID,
                    includingSubProducts: queries?.contains("include_sub_products=true") ?? false,
                    entries: stockEntries
                )
                try swiftDataSync.syncPersistentCollection(stockEntries, scope: #Predicate<StockEntry> { productIDs.contains($0.productID) })

            case .priceHistory:
                _ = try await getProductPriceHistory(productID: productID)
            }
        } catch {
            GrocyLogger.error("Data request failed for \(stockModeGet). Message: \("\(error)")")
            self.failedToLoadErrors.append(error)
        }
    }

    /// The products whose stock entries an answer of `/stock/products/{productId}/entries` holds completely.
    private func stockEntriesScope(productID: Int, includingSubProducts: Bool, entries: StockEntries) throws -> [Int] {
        var productIDs: Set<Int> = [productID]
        productIDs.formUnion(entries.map(\.productID))
        if includingSubProducts {
            let parentID: Int? = productID
            let subProducts = try modelContext.fetch(FetchDescriptor<MDProduct>(predicate: #Predicate { $0.parentProductID == parentID }))
            productIDs.formUnion(subProducts.map(\.id))
        }
        return Array(productIDs)
    }

    /// The product's purchase prices, newest first. Kept in memory only (`stockProductPriceHistories`), not in SwiftData.
    @discardableResult
    func getProductPriceHistory(productID: Int) async throws -> ProductPriceHistories {
        let priceHistory: ProductPriceHistories = try await grocyApi.getStockProductInfo(stockModeGet: .priceHistory, productID: productID, queries: nil)
        self.stockProductPriceHistories[productID] = priceHistory
        return priceHistory
    }

    func putStockProductEntry(id: Int, content: StockEntry) async throws -> StockJournal {
        let jsonContent = try jsonEncoder.encode(content)
        return try await grocyApi.putStockEntry(entryID: id, content: jsonContent)
    }

    func printStockEntryLabel(entryID: Int) async throws {
        try await grocyApi.printStockEntryLabel(entryID: entryID)
    }

    func postStockObject<T: Codable>(id: Int, stockModePost: StockProductPost, content: T) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        let stockJournalReturn: StockJournal = try await grocyApi.postStock(id: id, content: jsonContent, stockModePost: stockModePost)
        self.lastStockActions.append(contentsOf: stockJournalReturn)
    }

    func undoBookingWithID(id: Int) async throws {
        return try await grocyApi.undoBookingWithID(id: id)
    }

    /// A product, user or recipe picture by its encoded file name, cached until the cached data is deleted. All sizes share
    /// one entry per picture, so the first size loaded is the one every caller gets.
    func getPicture(_ type: PictureType, fileName: String, bestFitHeight: Int? = nil, bestFitWidth: Int? = nil) async throws -> Data? {
        let key = Self.pictureCacheKey(type, fileName: fileName)
        if let cached = pictures[key] {
            return cached
        }
        let pictureData = try await grocyApi.getFile(fileName: fileName, groupName: type.rawValue, bestFitHeight: bestFitHeight, bestFitWidth: bestFitWidth)
        pictures[key] = pictureData
        return pictureData
    }

    private static func pictureCacheKey(_ type: PictureType, fileName: String) -> String {
        "\(type.rawValue)/\(fileName)"
    }

    func uploadFileData(fileData: Data, groupName: String, fileName: String) async throws {
        try await grocyApi.putFileData(fileData: fileData, fileName: fileName, groupName: groupName)
    }

    func deleteFile(groupName: String, fileName: String) async throws {
        try await grocyApi.deleteFile(fileName: fileName, groupName: groupName)
    }

    func externalBarcodeLookup(barcode: String) async throws -> ExternalBarcodeLookup? {
        return try await grocyApi.externalBarcodeLookup(barcode: barcode)
    }

    // MARK: - Shopping Lists
    func shoppingListAction(content: ShoppingListAction, actionType: ShoppingListActionType) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.shoppingListAction(content: jsonContent, actionType: actionType)
    }

    /// Copies a shopping list with its items (Grocy 4.8.0) and returns the copy's ID.
    func copyShoppingList(listID: Int) async throws -> Int {
        let jsonContent = try jsonEncoder.encode(ShoppingListAction(listID: listID))
        return try await grocyApi.shoppingListCopy(content: jsonContent).createdObjectID
    }

    func printShoppingListThermal(shoppingListID: Int, printHeader: Bool) async throws {
        try await grocyApi.printShoppingListThermal(shoppingListID: shoppingListID, printHeader: printHeader)
    }

    /// Removes the done items of a shopping list.
    func clearDoneItems(listID: Int) async throws {
        let jsonContent = try jsonEncoder.encode(ShoppingListClearAction(listID: listID, doneOnly: true))
        try await grocyApi.shoppingListAction(content: jsonContent, actionType: .clearDone)
    }

    /// The time a request to the server may take.
    func setTimeout(_ timeoutInterval: Double) {
        grocyApi.setTimeoutInterval(timeoutInterval: timeoutInterval)
    }

    /// Adds a product to a shopping list, or raises the amount of the item that's already there.
    func addProductToShoppingList(content: ShoppingListAddProductModel) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.shoppingListAddProduct(content: jsonContent)
    }

    // MARK: - Master Data
    /// Creates an object. The server picks its ID (`createdObjectID`): an `id` in `content` isn't sent, so a new object never
    /// collides with one created elsewhere since the last sync, nor takes over the ID of a deleted one.
    func postMDObject<T: Codable>(object: ObjectEntities, content: T) async throws -> SuccessfulCreationMessage {
        let jsonContent = try Self.removingID(from: jsonEncoder.encode(content))
        return try await grocyApi.postObject(object: object, content: jsonContent)
    }

    /// The JSON object without its top-level `id`. Other JSON is returned unchanged.
    nonisolated static func removingID(from json: Data) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: json) as? [String: Any], object["id"] != nil else { return json }
        object.removeValue(forKey: "id")
        return try JSONSerialization.data(withJSONObject: object)
    }

    func deleteMDObject(object: ObjectEntities, id: Int) async throws {
        try await grocyApi.deleteObjectWithID(object: object, id: id)
    }

    func putMDObjectWithID<T: Codable>(object: ObjectEntities, id: Int, content: T) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.putObjectWithID(object: object, id: id, content: jsonContent)
    }

    // MARK: - Userfields

    /// The userfields of an entity (e.g. `products` or `userentity-<name>`), in Grocy's order.
    func userfields(for entity: String) -> MDUserFields {
        mdUserFields
            .filter { $0.entity == entity }
            .sorted { ($0.sortNumber ?? .max, $0.name.localizedLowercase) < ($1.sortNumber ?? .max, $1.name.localizedLowercase) }
    }

    /// The userfield values of an object. Those of a stock entry (entity `stock`) are read by its `stock_id`, a text, those
    /// of all other objects by their ID.
    func getUserfieldValues(entity: String, objectID: some LosslessStringConvertible) async throws -> UserfieldValues {
        try await grocyApi.getUserfieldValues(entity: entity, objectID: String(objectID))
    }

    /// The userfield values of every object of an entity, by object ID, from one request (`/objects/{entity}` includes
    /// them). Objects without values are missing.
    func getUserfieldValuesOfObjects(_ object: ObjectEntities) async throws -> [Int: [String: String]] {
        let objects: [ObjectUserfieldValues] = try await grocyApi.getObject(object: object)
        var values: [Int: [String: String]] = [:]
        for object in objects {
            if let objectValues = object.userfields?.values, !objectValues.isEmpty {
                values[object.id] = objectValues
            }
        }
        return values
    }

    /// Saves changed userfield values. Only the given fields change, the others keep their values.
    func putUserfieldValues(entity: String, objectID: some LosslessStringConvertible, values: [String: String]) async throws {
        guard !values.isEmpty else { return }
        let jsonContent = try jsonEncoder.encode(UserfieldValues(values))
        try await grocyApi.putUserfieldValues(entity: entity, objectID: String(objectID), content: jsonContent)
        GrocyLogger.info("Saving userfields of \(entity) \(String(objectID)) was successful.")
    }

    /// Saves what a form changed in the userfields of an object: uploads new files, saves the values,
    /// then deletes the files that were replaced or removed.
    func saveUserfields(entity: String, objectID: some LosslessStringConvertible, changes: UserfieldChanges) async throws {
        for (encodedStoredName, data) in changes.uploads {
            try await grocyApi.putFileData(fileData: data, fileName: encodedStoredName, groupName: MDUserField.fileGroup)
        }
        try await putUserfieldValues(entity: entity, objectID: objectID, values: changes.values)
        for encodedStoredName in changes.obsoleteFiles {
            do {
                try await grocyApi.deleteFile(fileName: encodedStoredName, groupName: MDUserField.fileGroup)
            } catch {
                GrocyLogger.warning("Deleting a replaced userfield file failed. \(error)")
            }
        }
    }

    /// Saves the userfields of an edited stock entry. Unlike all others, they're sent under the ID of the edit's transaction,
    /// like Grocy's web form does: the server moves them to the entry's `stock_id`. It drops new values sent there directly,
    /// without an error.
    func saveStockEntryUserfields(bookings: StockJournal, changes: UserfieldChanges) async throws {
        guard changes != UserfieldChanges() else { return }
        guard let transactionID = bookings.first?.transactionID, !transactionID.isEmpty else {
            throw APIError.invalidResponse
        }
        try await saveUserfields(entity: ObjectEntities.stock.rawValue, objectID: transactionID, changes: changes)
    }

    /// A file of a file or picture userfield. Pictures are scaled to fit `bestFitWidth`.
    func getUserfieldFile(value: String, bestFitWidth: Int? = nil) async throws -> Data? {
        guard let encodedStoredName = MDUserField.encodedStoredFileName(of: value) else { return nil }
        if let bestFitWidth {
            return try await grocyApi.getFile(fileName: encodedStoredName, groupName: MDUserField.fileGroup, bestFitHeight: nil, bestFitWidth: bestFitWidth)
        }
        return try await grocyApi.getFileUnmodified(fileName: encodedStoredName, groupName: MDUserField.fileGroup)
    }

    // MARK: - Chores
    func getChoreDetails(id: Int) async {
        do {
            let choreDetails = try await grocyApi.getChoreDetails(id: id)

            self.choreDetails[id] = choreDetails
            let fetchDescriptor = FetchDescriptor<ChoreDetails>(
                predicate: #Predicate { details in
                    details.choreID == id
                }
            )
            if let existingObject = try modelContext.fetch(fetchDescriptor).first {
                self.modelContext.delete(existingObject)
            }
            self.modelContext.insert(choreDetails)
            try self.modelContext.save()
        } catch {
            GrocyLogger.error("Failed to get chore details. \(error)")
        }
    }

    func executeChore(id: Int, content: ChoreExecuteModel) async throws -> ChoreLogEntry {
        let jsonContent = try jsonEncoder.encode(content)
        return try await grocyApi.choreExecute(id: id, content: jsonContent)
    }

    func undoChoreWithID(id: Int) async throws {
        return try await grocyApi.undoChoreWithID(id: id)
    }

    // MARK: - Batteries
    func getBatteryDetails(id: Int) async throws -> BatteryDetails {
        return try await grocyApi.getBatteryDetails(id: id)
    }

    func chargeBattery(id: Int, content: BatteryChargeModel) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.batteryCharge(id: id, content: jsonContent)
    }

    func undoBatteryChargeCycle(id: Int) async throws {
        try await grocyApi.undoBatteryChargeCycle(id: id)
    }

    // MARK: - Equipment
    /// Downloads an instruction manual. Grocy expects the file name Base64 encoded in the path.
    func getInstructionManual(fileName: String) async throws -> Data {
        let encodedFileName = Data(fileName.utf8).base64EncodedString()
        return try await grocyApi.getFileUnmodified(fileName: encodedFileName, groupName: MDEquipment.instructionManualGroup)
    }

    func uploadInstructionManual(fileData: Data, fileName: String) async throws {
        let encodedFileName = Data(fileName.utf8).base64EncodedString()
        try await grocyApi.putFileData(fileData: fileData, fileName: encodedFileName, groupName: MDEquipment.instructionManualGroup)
    }

    func deleteInstructionManual(fileName: String) async throws {
        let encodedFileName = Data(fileName.utf8).base64EncodedString()
        try await grocyApi.deleteFile(fileName: encodedFileName, groupName: MDEquipment.instructionManualGroup)
    }

    // MARK: - Tasks
    func executeTask(taskID: Int, content: TaskExecuteModel) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.taskComplete(taskID: taskID, content: jsonContent)
    }

    func undoTask(taskID: Int) async throws {
        return try await grocyApi.taskUndo(taskID: taskID)
    }

    // MARK: - Recipes
    func addNotFulfilledProductsToShoppinglist(recipeID: Int, content: RecipeAddToShLModel) async throws {
        let jsonContent = try jsonEncoder.encode(content)
        try await grocyApi.addNotFulfilledProductsToShoppinglist(id: recipeID, content: jsonContent)
    }

    func consumeRecipe(recipeID: Int) async throws {
        try await grocyApi.recipeConsume(id: recipeID)
    }

    /// Copies a recipe on the server and returns the copy's ID.
    @discardableResult
    func copyRecipe(recipeID: Int) async throws -> Int {
        let copyID = try await grocyApi.recipeCopy(id: recipeID).createdObjectID
        await copyUserfieldValuesIfNeeded(entity: "recipes", from: recipeID, to: copyID)
        return copyID
    }

    /// Copies a product on the server and returns the copy's ID.
    func copyProduct(productID: Int) async throws -> Int {
        let copyID = try await grocyApi.copyProduct(id: productID).createdObjectID
        await copyUserfieldValuesIfNeeded(entity: "products", from: productID, to: copyID)
        return copyID
    }

    /// Grocy 4.8.0 copies the userfield values with a product or recipe. On older servers the app copies them, like Grocy does now.
    /// The copy itself already succeeded, so a failure here is only logged.
    private func copyUserfieldValuesIfNeeded(entity: String, from originalID: Int, to copyID: Int) async {
        guard !serverSupports(.copyUserfieldsOnCopy) else { return }
        do {
            let values = try await grocyApi.getUserfieldValues(entity: entity, objectID: String(originalID)).values
            try await putUserfieldValues(entity: entity, objectID: copyID, values: values)
        } catch {
            GrocyLogger.warning("Copying the userfields of \(entity) \(originalID) to the copy \(copyID) failed. \(error)")
        }
    }

    /// Merges a product into another, like Grocy web: its stock, journal, barcodes, conversions, recipe ingredients,
    /// meal plan and shopping list entries go to the kept product, then it's deleted.
    func mergeProducts(keepID: Int, removeID: Int) async throws {
        try await grocyApi.mergeProducts(keepID: keepID, removeID: removeID)
    }
}
