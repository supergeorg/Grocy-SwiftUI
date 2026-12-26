//
//  GrocyAPI.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 13.11.20.
//

import Foundation

public enum ObjectEntities: String, CaseIterable {
    case products
    case product_barcodes
    case chores
    case chores_log
    case batteries
    case battery_charge_cycles
    case locations
    case quantity_units
    case quantity_unit_conversions
    case shopping_list
    case shopping_lists
    case shopping_locations
    case recipes
    case recipes_pos
    case recipes_pos_resolved
    case recipes_nestings
    case tasks
    case task_categories
    case product_groups
    case equipment
    case userfields
    case userentities
    case userobjects
    case meal_plan
    case meal_plan_sections
    case stock_log
    case stock
    case stock_current_locations
    /// Views of Grocy web's stock overview: a product's last purchase and its average price. Only kept in memory.
    case products_last_purchased
    case products_average_price
}

public enum AdditionalEntities: String, CaseIterable {
    case system_info, system_db_changed_time, system_config, stock, volatileStock, users, current_user, user_settings, recipeFulfillments, chores, batteries
}

public enum StockProductPost: String {
    case add, consume, transfer, inventory, open
}

public enum StockProductGet: String {
    case details, locations, entries, priceHistory
}

public enum ShoppingListActionType: String {
    case clear, clearDone, addExpired, addOverdue, addMissing
}

@MainActor
protocol GrocyAPI {
    var isLoggedIn: Bool { get }
    func setLoginData(baseURL: String, apiKey: String, customHeaders: [String: String])
    /// Trusts the certificate with this SHA-256 fingerprint for the server's host, even if the system doesn't (#195).
    func setTrustedCertificate(fingerprint: String?)
    /// The server certificate the system refused in the last connection, if any.
    var untrustedCertificate: UntrustedCertificate? { get }
    func cancelAllTasks()
    func clearLoginData()
    func setHassData(hassURL: String, hassToken: String) async
    func clearHassData()
    func setTimeoutInterval(timeoutInterval: Double)
    // MARK: - System
    func getSystemInfo() async throws -> SystemInfo
    func getSystemDBChangedTime() async throws -> SystemDBChangedTime
    func getSystemTime() async throws -> SystemTime
    func getSystemConfig() async throws -> SystemConfig
    // MARK: - Calendar
    func getCalendarSharingLink() async throws -> CalendarSharingLink
    // MARK: - User management
    func getUsers() async throws -> GrocyUsers
    func postUser(user: Data) async throws
    func putUserWithID(id: Int, user: Data) async throws
    func deleteUserWithID(id: Int) async throws
    func getPermissionHierarchy() async throws -> GrocyPermissions
    func getUserPermissions(id: Int) async throws -> GrocyUserPermissions
    func putUserPermissions(id: Int, content: Data) async throws
    // MARK: - Recipes
    func getRecipeFulfillments() async throws -> RecipeFulfilments
    func addNotFulfilledProductsToShoppinglist(id: Int, content: Data) async throws
    func recipeConsume(id: Int) async throws
    func recipeCopy(id: Int) async throws -> SuccessfulCreationMessage
    // MARK: - Chores
    func getChores() async throws -> Chores
    func getChoreDetails(id: Int) async throws -> ChoreDetails
    func choreExecute(id: Int, content: Data) async throws -> ChoreLogEntry
    func undoChoreWithID(id: Int) async throws
    // MARK: - Batteries
    func getBatteries() async throws -> Batteries
    func getBatteryDetails(id: Int) async throws -> BatteryDetails
    func batteryCharge(id: Int, content: Data) async throws
    func undoBatteryChargeCycle(id: Int) async throws
    // MARK: - Current user
    func getUser() async throws -> GrocyUsers
    func getUserSettings() async throws -> GrocyUserSettings
    func getUserSettingKey<T: Codable>(settingKey: String) async throws -> T
    func putUserSettingKey(settingKey: String, content: Data) async throws
    // MARK: - Stock
    func getStock() async throws -> Stock
    func getStockJournal() async throws -> StockJournal
    func getVolatileStock(dueSoonDays: Int) async throws -> VolatileStock
    func getStockProductInfo<T: Codable>(stockModeGet: StockProductGet, productID: Int, queries: [String]?) async throws -> T
    func putStockEntry(entryID: Int, content: Data) async throws -> StockJournal
    func printStockEntryLabel(entryID: Int) async throws
    func postStock<T: Codable>(id: Int, content: Data, stockModePost: StockProductPost) async throws -> T
    func copyProduct(id: Int) async throws -> SuccessfulCreationMessage
    func mergeProducts(keepID: Int, removeID: Int) async throws
    func undoBookingWithID(id: Int) async throws
    func externalBarcodeLookup(barcode: String) async throws -> ExternalBarcodeLookup?
    // MARK: - Shopping List
    func shoppingListAddItem(content: Data) async throws
    func shoppingListAction(content: Data, actionType: ShoppingListActionType) async throws
    func shoppingListCopy(content: Data) async throws -> SuccessfulCreationMessage
    func printShoppingListThermal(shoppingListID: Int, printHeader: Bool) async throws
    func shoppingListAddProduct(content: Data) async throws
    // MARK: - Master Data
    func getObject<T: Codable>(object: ObjectEntities) async throws -> T
    /// The server's undecoded answer for all objects of an entity, to decode it in the background.
    func getObjectData(object: ObjectEntities) async throws -> Data
    /// The same for the other entities that are stored in SwiftData. `dueSoonDays` is only for the volatile stock.
    func getAdditionalData(_ entity: AdditionalEntities, dueSoonDays: Int?) async throws -> Data
    func postObject<T: Codable>(object: ObjectEntities, content: Data) async throws -> T
    func getObjectWithID<T: Codable>(object: ObjectEntities, id: Int) async throws -> T
    func putObjectWithID(object: ObjectEntities, id: Int, content: Data) async throws
    func deleteObjectWithID(object: ObjectEntities, id: Int) async throws
    // MARK: - Userfields
    /// `objectID` is the object's ID. For stock entries (entity `stock`), it's the `stock_id` to read the values and the ID of
    /// a purchase or edit transaction to save them.
    func getUserfieldValues(entity: String, objectID: String) async throws -> UserfieldValues
    func putUserfieldValues(entity: String, objectID: String, content: Data) async throws
    // MARK: - Files
    func getFile(fileName: String, groupName: String, bestFitHeight: Int?, bestFitWidth: Int?) async throws -> Data
    func getFileUnmodified(fileName: String, groupName: String) async throws -> Data
    func putFileData(fileData: Data, fileName: String, groupName: String) async throws
    func deleteFile(fileName: String, groupName: String) async throws
    // MARK: - Tasks
    func taskComplete(taskID: Int, content: Data) async throws
    func taskUndo(taskID: Int) async throws
}

public class GrocyApi: GrocyAPI {
    var hassAuthenticator: HomeAssistantAuthenticator?

    private var timeoutInterval: Double = 60.0

    private var baseURL: String = ""
    private var apiKey: String = ""
    private var customHeaders: [String: String] = [:]

    var isLoggedIn: Bool = false

    /// All calls to the server go through this session, so its delegate can trust a certificate the person accepted (#195).
    private let session = URLSession(configuration: .default, delegate: ServerTrustDelegate(), delegateQueue: nil)
    private var trustDelegate: ServerTrustDelegate? { session.delegate as? ServerTrustDelegate }

    deinit {
        // A session keeps its delegate until it's invalidated.
        session.finishTasksAndInvalidate()
    }

    func setTrustedCertificate(fingerprint: String?) {
        trustDelegate?.setTrustedCertificate(fingerprint: fingerprint, host: URL(string: baseURL)?.host())
    }

    var untrustedCertificate: UntrustedCertificate? {
        trustDelegate?.lastUntrustedCertificate
    }

    func cancelAllTasks() {
        session.getAllTasks { tasks in
            for task in tasks {
                task.cancel()
            }
        }
    }

    func setLoginData(baseURL: String, apiKey: String, customHeaders: [String: String] = [:]) {
        // An invalid address is reported by the first request.
        let baseURL = ServerURL.trimmed(baseURL)
        guard !baseURL.isEmpty else {
            GrocyLogger.error("setLoginData called with empty baseURL")
            return
        }
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.customHeaders = customHeaders
        self.isLoggedIn = true
    }

    func clearLoginData() {
        self.baseURL = ""
        self.apiKey = ""
        self.customHeaders.removeAll()
        self.isLoggedIn = false
    }

    func setHassData(hassURL: String, hassToken: String) {
        // The same trust as the API: Ingress runs on the server's host.
        self.hassAuthenticator = HomeAssistantAuthenticator(hassURL: hassURL, hassToken: hassToken, trustDelegate: trustDelegate ?? ServerTrustDelegate())
    }

    func clearHassData() {
        self.hassAuthenticator = nil
    }

    func setTimeoutInterval(timeoutInterval: Double) {
        self.timeoutInterval = timeoutInterval
    }

    private enum Method: String {
        case GET
        case POST
        case DELETE
        case PUT
    }

    private func callGetFileData(
        _ endPoint: Endpoint,
        fileName: String? = nil,
        groupName: String? = nil,
        bestFitHeight: Int? = nil,
        bestFitWidth: Int? = nil,
        servedAsPicture: Bool = true
    ) async throws -> Data {
        // Grocy only serves images with this; other files (e.g. PDF manuals) must be fetched without it.
        var queries = servedAsPicture ? ["force_serve_as=picture"] : []
        if let bestFitHeight = bestFitHeight { queries.append("best_fit_height=\(bestFitHeight)") }
        if let bestFitWidth = bestFitWidth { queries.append("best_fit_width=\(bestFitWidth)") }

        let hassIngressToken = try await currentHassIngressToken()
        let urlRequest = try request(
            for: endPoint,
            method: .GET,
            fileName: fileName,
            groupName: groupName,
            isOctet: true,
            queries: queries.isEmpty ? nil : queries,
            hassIngressToken: hassIngressToken
        )
        let (resultData, resultCode) = try await session.data(for: urlRequest)
        if let httpResponse = resultCode as? HTTPURLResponse {
            if httpResponse.statusCode == 200 {
                return resultData
            } else if httpResponse.statusCode == 204 {
                throw APIError.serverError(errorMessage: "No content found. Wrong image?")
            } else {
                try Self.throwIfGatewayError(httpResponse)
                do {
                    let responseErrorDecoded = try JSONDecoder().decode(ErrorMessage.self, from: resultData)
                    throw APIError.errorString(description: responseErrorDecoded.errorMessage)
                } catch let error as DecodingError {
                    throw APIError.decodingError(error: error)
                }
            }
        } else {
            throw APIError.internalError
        }
    }

    private func callUploadFileData(
        _ endPoint: Endpoint,
        fileData: Data,
        id: String? = nil,
        fileName: String? = nil,
        groupName: String? = nil
    ) async throws {
        let hassIngressToken = try await currentHassIngressToken()
        let urlRequest = try request(
            for: endPoint,
            method: .PUT,
            id: id,
            fileName: fileName,
            groupName: groupName,
            isOctet: true,
            hassIngressToken: hassIngressToken
        )
        let (resultData, resultCode) = try await session.upload(for: urlRequest, from: fileData)
        if let httpResponse = resultCode as? HTTPURLResponse {
            if httpResponse.statusCode != 204 {
                try Self.throwIfGatewayError(httpResponse)
                do {
                    let responseErrorDecoded = try JSONDecoder().decode(ErrorMessage.self, from: resultData)
                    throw APIError.errorString(description: responseErrorDecoded.errorMessage)
                } catch let error as DecodingError {
                    throw APIError.decodingError(error: error)
                }
            }
        } else {
            throw APIError.internalError
        }
    }

    private func callEmptyResponse(
        _ endPoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        fileName: String? = nil,
        groupName: String? = nil,
        content: Data? = nil,
        queries: [String]? = nil
    ) async throws {
        let hassIngressToken = try await currentHassIngressToken()
        try await self.callAPIEmptyResponse(
            endPoint,
            method: method,
            object: object,
            id: id,
            fileName: fileName,
            groupName: groupName,
            content: content,
            queries: queries,
            hassIngressToken: hassIngressToken
        )
    }

    private func callAPIEmptyResponse(
        _ endPoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        fileName: String? = nil,
        groupName: String? = nil,
        content: Data? = nil,
        queries: [String]? = nil,
        hassIngressToken: String? = nil
    ) async throws {
        let urlRequest = try request(
            for: endPoint,
            method: method,
            object: object,
            id: id,
            fileName: fileName,
            groupName: groupName,
            content: content,
            queries: queries,
            hassIngressToken: hassIngressToken
        )
        let result = try await session.data(for: urlRequest)
        if let httpResponse = result.1 as? HTTPURLResponse {
            if !((200...299).contains(httpResponse.statusCode)) {
                try Self.throwIfGatewayError(httpResponse)
                do {
                    let responseErrorDecoded = try JSONDecoder().decode(ErrorMessage.self, from: result.0)
                    throw APIError.errorString(description: responseErrorDecoded.errorMessage)
                } catch let error as DecodingError {
                    throw APIError.decodingError(error: error)
                }
            }
        } else {
            throw APIError.internalError
        }
    }

    private func call<T: Codable>(
        _ endPoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        content: Data? = nil,
        queries: [String]? = nil
    ) async throws -> T {
        let hassIngressToken = try await currentHassIngressToken()
        return try await self.callAPI(endPoint, method: method, object: object, id: id, content: content, queries: queries, hassIngressToken: hassIngressToken)
    }

    /// The Home Assistant Ingress session, which every request through Ingress needs (also pictures and other files),
    /// or `nil` for a server reached directly.
    private func currentHassIngressToken() async throws -> String? {
        guard let hassAuthenticator else { return nil }
        return try await hassAuthenticator.validTokenAsync()
    }

    private func callAPI<T: Codable>(
        _ endPoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        content: Data? = nil,
        queries: [String]? = nil,
        hassIngressToken: String? = nil
    ) async throws -> T {
        let data = try await callAPIData(
            endPoint,
            method: method,
            object: object,
            id: id,
            content: content,
            queries: queries,
            hassIngressToken: hassIngressToken
        )
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingError(error: error)
        }
    }

    /// The body of a successful answer. Anything else is thrown as an error.
    private func callAPIData(
        _ endPoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        content: Data? = nil,
        queries: [String]? = nil,
        hassIngressToken: String? = nil
    ) async throws -> Data {
        let urlRequest = try request(
            for: endPoint,
            method: method,
            object: object,
            id: id,
            content: content,
            queries: queries,
            hassIngressToken: hassIngressToken
        )
        let result = try await session.data(for: urlRequest)
        guard let httpResponse = result.1 as? HTTPURLResponse else { throw APIError.internalError }
        if (200...299).contains(httpResponse.statusCode) { return result.0 }
        try Self.throwIfGatewayError(httpResponse)
        do {
            let responseErrorDecoded = try JSONDecoder().decode(ErrorMessage.self, from: result.0)
            throw APIError.errorString(description: responseErrorDecoded.errorMessage)
        } catch let error as DecodingError {
            throw APIError.decodingError(error: error)
        }
    }

    /// A proxy in front of Grocy (Home Assistant, a reverse proxy) answers 502–504 with an HTML page when Grocy
    /// doesn't answer. That's a server that can't be reached, not an answer that can't be read.
    private static func throwIfGatewayError(_ response: HTTPURLResponse) throws {
        if (502...504).contains(response.statusCode) {
            throw APIError.serverUnavailable(statusCode: response.statusCode)
        }
    }

    private func request(
        for endpoint: Endpoint,
        method: Method,
        object: ObjectEntities? = nil,
        id: String? = nil,
        fileName: String? = nil,
        groupName: String? = nil,
        isOctet: Bool = false,
        content: Data? = nil,
        queries: [String]? = nil,
        hassIngressToken: String? = nil
    ) throws -> URLRequest {
        // Normalize baseURL without mutating the property
        var normalizedBaseURL = self.baseURL
        if normalizedBaseURL.hasSuffix("/") { normalizedBaseURL = String(normalizedBaseURL.dropLast()) }

        // Validate that baseURL is set and not empty to prevent relative URLs
        if normalizedBaseURL.trimmingCharacters(in: .whitespaces).isEmpty {
            GrocyLogger.error("GrocyAPI: baseURL is not set. Call setLoginData() first before making API requests.")
            throw APIError.invalidServerURL
        }

        // The person types the server's address, so a wrong one is an error to show, not a reason to crash (#251).
        // Checked before the path is added: "http://" with a path would become a server named "api".
        guard ServerURL.webURL(from: normalizedBaseURL) != nil else {
            GrocyLogger.error("GrocyAPI: the server URL isn't a valid http:// or https:// address.")
            throw APIError.invalidServerURL
        }

        // Build the complete path with proper URL construction
        var path = normalizedBaseURL
        if !path.hasSuffix("/api") {
            path.append("/api")
        }
        path.append(endpoint.rawValue)
        if path.contains("{entity}") { path = path.replacingOccurrences(of: "{entity}", with: object!.rawValue) }
        if path.contains("{objectId}") { path = path.replacingOccurrences(of: "{objectId}", with: id!) }
        if path.contains("{userId}") { path = path.replacingOccurrences(of: "{userId}", with: id!) }
        if path.contains("{entryId}") { path = path.replacingOccurrences(of: "{entryId}", with: id!) }
        if path.contains("{productId}") { path = path.replacingOccurrences(of: "{productId}", with: id!) }
        // The merge takes two IDs, passed as "keep,remove".
        if path.contains("{productIdToKeep}"), let ids = id?.split(separator: ","), ids.count == 2 {
            path = path.replacingOccurrences(of: "{productIdToKeep}", with: ids[0]).replacingOccurrences(of: "{productIdToRemove}", with: ids[1])
        }
        if path.contains("{bookingId}") { path = path.replacingOccurrences(of: "{bookingId}", with: id!) }
        if path.contains("{transactionId}") { path = path.replacingOccurrences(of: "{transactionId}", with: id!) }
        if path.contains("{barcode}") { path = path.replacingOccurrences(of: "{barcode}", with: id!) }
        if path.contains("{recipeId}") { path = path.replacingOccurrences(of: "{recipeId}", with: id!) }
        if path.contains("{choreId}") { path = path.replacingOccurrences(of: "{choreId}", with: id!) }
        if path.contains("{executionId}") { path = path.replacingOccurrences(of: "{executionId}", with: id!) }
        if path.contains("{batteryId}") { path = path.replacingOccurrences(of: "{batteryId}", with: id!) }
        if path.contains("{chargeCycleId}") { path = path.replacingOccurrences(of: "{chargeCycleId}", with: id!) }
        if path.contains("{taskId}") { path = path.replacingOccurrences(of: "{taskId}", with: id!) }
        if path.contains("{fileName}") { path = path.replacingOccurrences(of: "{fileName}", with: fileName!) }
        if path.contains("{group}") { path = path.replacingOccurrences(of: "{group}", with: groupName!) }
        if path.contains("{settingKey}") { path = path.replacingOccurrences(of: "{settingKey}", with: id!) }
        if let queries = queries {
            let query = queries.joined(separator: "&")
            path += "?\(query)"
        }

        guard let url = ServerURL.webURL(from: path) else {
            GrocyLogger.error("GrocyAPI: the path of the request isn't valid.")
            throw APIError.invalidServerURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        var headers = [
            "Content-Type": isOctet ? "application/octet-stream" : "application/json",
            "Accept": "application/json",
            "GROCY-API-KEY": self.apiKey,
        ]
        headers.merge(self.customHeaders) { current, _ in current }
        request.allHTTPHeaderFields = headers

        if let hassIngressToken = hassIngressToken {
            request.addValue("ingress_session=\(hassIngressToken)", forHTTPHeaderField: "Cookie")
        }
        if content != nil {
            request.httpBody = content
        }

        GrocyLogger.debug("\(method.rawValue) \(url.path())")

        request.timeoutInterval = self.timeoutInterval
        return request
    }
}

extension GrocyApi {
    private enum Endpoint: String {
        //        Generic entity interactions
        case objectsEntity = "/objects/{entity}"
        case objectsEntityWithID = "/objects/{entity}/{objectId}"
        // The userfield entity is a string (e.g. `userentity-<name>`), not an `ObjectEntities`, so it's part of the ID: `<entity>/<objectId>`.
        case userfieldsEntity = "/userfields/{objectId}"
        //        System
        case systemInfo = "/system/info"
        case systemDBChangedTime = "/system/db-changed-time"
        case systemConfig = "/system/config"
        case systemTime = "/system/time"
        case systemLogMissingLocalization = "/system/log-missing/localization"
        //        User management
        case users = "/users"
        case usersWithID = "/users/{userId}"
        case usersWithIDPermissions = "/users/{userId}/permissions"
        case permissionHierarchy = "/objects/permission_hierarchy"
        //        Current user
        case user = "/user"
        case userSettings = "/user/settings"
        case userSettingsWithKey = "/user/settings/{settingKey}"
        //        Stock
        case stock = "/stock"
        case stockEntryWithID = "/stock/entry/{entryId}"
        case stockEntryWithIDPrintlabel = "/stock/entry/{entryId}/printlabel"
        case stockVolatile = "/stock/volatile"
        case stockProductWithId = "/stock/products/{productId}"
        case stockProductWithIdLocations = "/stock/products/{productId}/locations"
        case stockProductWithIdEntries = "/stock/products/{productId}/entries"
        case stockProductWithIdPriceHistory = "/stock/products/{productId}/price-history"
        case stockProductWithIDAdd = "/stock/products/{productId}/add"
        case stockProductWithIDConsume = "/stock/products/{productId}/consume"
        case stockProductWithIDTransfer = "/stock/products/{productId}/transfer"
        case stockProductWithIDInventory = "/stock/products/{productId}/inventory"
        case stockProductWithIDOpen = "/stock/products/{productId}/open"
        case stockProductMergeWithIDs = "/stock/products/{productIdToKeep}/merge/{productIdToRemove}"
        case stockProductWithIDCopy = "/stock/products/{productId}/copy"
        case stockLocationsWithIdEntries = "/stock/locations/{locationId}/entries"
        case stockShoppingListAddMissing = "/stock/shoppinglist/add-missing-products"
        case stockShoppingListAddOverdue = "/stock/shoppinglist/add-overdue-products"
        case stockShoppingListAddExpired = "/stock/shoppinglist/add-expired-products"
        case stockShoppingListCopy = "/stock/shoppinglist/copy"
        case stockShoppingListClear = "/stock/shoppinglist/clear"
        case stockShoppingListAddProduct = "/stock/shoppinglist/add-product"
        case stockShoppingListRemoveProduct = "/stock/shoppinglist/remove-product"
        case printShoppingListThermal = "/print/shoppinglist/thermal"
        case stockBookingWithIdUndo = "/stock/bookings/{bookingId}/undo"
        case stockTransactionWithID = "/stock/transactions/{transactionId}"
        case stockTransactionWithIDUndo = "/stock/transactions/{transactionId}/undo"
        case stockBarcodeExternalLookup = "/stock/barcodes/external-lookup/{barcode}"
        //        Recipes
        case recipeWithIDAddNotFulfilledShoppingList = "/recipes/{recipeId}/add-not-fulfilled-products-to-shoppinglist"
        case recipeWithIDFulfillment = "/recipes/{recipeId}/fulfillment"
        case recipeWithIDConsume = "/recipes/{recipeId}/consume"
        case recipesFulfillment = "/recipes/fulfillment"
        case recipeWithIDCopy = "/recipes/{recipeId}/copy"
        //        Chores
        case chores = "/chores"
        case choreWithID = "/chores/{choreId}"
        case choreWithIDExecute = "/chores/{choreId}/execute"
        case choreExecutionWithIDUndo = "/chores/executions/{executionId}/undo"
        case choreExecutionsCalculateNext = "/chores/executions/calculate-next-assignments"
        //        Batteries
        case batteries = "/batteries"
        case batteryWithID = "/batteries/{batteryId}"
        case batteryWithIDCharge = "/batteries/{batteryId}/charge"
        case batteryChargeCycleUndo = "/batteries/charge-cycles/{chargeCycleId}/undo"
        //        Tasks
        case tasks = "/tasks"
        case taskWithIDComplete = "/tasks/{taskId}/complete"
        case taskWithIDUndo = "/tasks/{taskId}/undo"
        //        Calendar
        case calendariCal = "/calendar/ical"
        case calendariCalSharingLink = "/calendar/ical/sharing-link"
        //        Files
        case filesGroupFilename = "/files/{group}/{fileName}"
    }
}

extension GrocyApi {
    // MARK: - System

    func getSystemInfo() async throws -> SystemInfo {
        return try await call(.systemInfo, method: .GET)
    }

    func getSystemDBChangedTime() async throws -> SystemDBChangedTime {
        return try await call(.systemDBChangedTime, method: .GET)
    }

    func getSystemTime() async throws -> SystemTime {
        return try await call(.systemTime, method: .GET)
    }

    func getSystemConfig() async throws -> SystemConfig {
        return try await call(.systemConfig, method: .GET)
    }

    // MARK: - Calendar

    func getCalendarSharingLink() async throws -> CalendarSharingLink {
        return try await call(.calendariCalSharingLink, method: .GET)
    }

    // MARK: - User management

    func getUsers() async throws -> GrocyUsers {
        return try await call(.users, method: .GET)
    }

    func getUserSettings() async throws -> GrocyUserSettings {
        return try await call(.userSettings, method: .GET)
    }

    func getUserSettingKey<T: Codable>(settingKey: String) async throws -> T {
        return try await call(.userSettingsWithKey, method: .GET, id: settingKey)
    }

    func putUserSettingKey(settingKey: String, content: Data) async throws {
        return try await callEmptyResponse(.userSettingsWithKey, method: .PUT, id: settingKey, content: content)
    }

    func postUser(user: Data) async throws {
        return try await callEmptyResponse(.users, method: .POST, content: user)
    }

    func putUserWithID(id: Int, user: Data) async throws {
        return try await callEmptyResponse(.usersWithID, method: .PUT, id: String(id), content: user)
    }

    func deleteUserWithID(id: Int) async throws {
        return try await callEmptyResponse(.usersWithID, method: .DELETE, id: String(id))
    }

    func getPermissionHierarchy() async throws -> GrocyPermissions {
        return try await call(.permissionHierarchy, method: .GET)
    }

    func getUserPermissions(id: Int) async throws -> GrocyUserPermissions {
        return try await call(.usersWithIDPermissions, method: .GET, id: String(id))
    }

    func putUserPermissions(id: Int, content: Data) async throws {
        return try await callEmptyResponse(.usersWithIDPermissions, method: .PUT, id: String(id), content: content)
    }

    // MARK: - Recipes
    func getRecipeFulfillments() async throws -> RecipeFulfilments {
        return try await call(.recipesFulfillment, method: .GET)
    }
    func addNotFulfilledProductsToShoppinglist(id: Int, content: Data) async throws {
        try await callEmptyResponse(.recipeWithIDAddNotFulfilledShoppingList, method: .POST, id: String(id), content: content)
    }
    func recipeConsume(id: Int) async throws {
        try await callEmptyResponse(.recipeWithIDConsume, method: .POST, id: String(id))
    }
    func recipeCopy(id: Int) async throws -> SuccessfulCreationMessage {
        return try await call(.recipeWithIDCopy, method: .POST, id: String(id))
    }

    // MARK: - Chores
    func getChores() async throws -> Chores {
        return try await call(.chores, method: .GET)
    }

    func getChoreDetails(id: Int) async throws -> ChoreDetails {
        return try await call(.choreWithID, method: .GET, id: String(id))
    }

    func choreExecute(id: Int, content: Data) async throws -> ChoreLogEntry {
        return try await call(.choreWithIDExecute, method: .POST, id: String(id), content: content)
    }

    func undoChoreWithID(id: Int) async throws {
        return try await callEmptyResponse(.choreExecutionWithIDUndo, method: .POST, id: String(id))
    }

    // MARK: - Batteries
    func getBatteries() async throws -> Batteries {
        return try await call(.batteries, method: .GET)
    }

    func getBatteryDetails(id: Int) async throws -> BatteryDetails {
        return try await call(.batteryWithID, method: .GET, id: String(id))
    }

    func batteryCharge(id: Int, content: Data) async throws {
        return try await callEmptyResponse(.batteryWithIDCharge, method: .POST, id: String(id), content: content)
    }

    func undoBatteryChargeCycle(id: Int) async throws {
        return try await callEmptyResponse(.batteryChargeCycleUndo, method: .POST, id: String(id))
    }

    // MARK: - Current user
    func getUser() async throws -> GrocyUsers {
        return try await call(.user, method: .GET)
    }

    // MARK: - Stock

    func getStock() async throws -> [StockElement] {
        return try await call(.stock, method: .GET)
    }

    func getStockJournal() async throws -> StockJournal {
        return try await call(.objectsEntity, method: .GET, object: .stock_log)
    }

    func getVolatileStock(dueSoonDays: Int) async throws -> VolatileStock {
        return try await call(.stockVolatile, method: .GET, queries: ["due_soon_days=\(dueSoonDays)"])
    }

    func getStockProductInfo<T: Codable>(stockModeGet: StockProductGet, productID: Int, queries: [String]? = nil) async throws -> T {
        switch stockModeGet {
        case .details:
            return try await call(.stockProductWithId, method: .GET, id: String(productID))
        case .entries:
            return try await call(.stockProductWithIdEntries, method: .GET, id: String(productID), queries: queries)
        case .locations:
            return try await call(.stockProductWithIdLocations, method: .GET, id: String(productID))
        case .priceHistory:
            return try await call(.stockProductWithIdPriceHistory, method: .GET, id: String(productID))
        }
    }

    func putStockEntry(entryID: Int, content: Data) async throws -> StockJournal {
        return try await call(.stockEntryWithID, method: .PUT, id: String(entryID), content: content)
    }

    /// Prints the stock entry's label on the server's label printer (feature flag `LABEL_PRINTER`).
    func printStockEntryLabel(entryID: Int) async throws {
        return try await callEmptyResponse(.stockEntryWithIDPrintlabel, method: .GET, id: String(entryID))
    }

    func postStock<T: Codable>(id: Int, content: Data, stockModePost: StockProductPost) async throws -> T {
        switch stockModePost {
        case .add:
            return try await call(.stockProductWithIDAdd, method: .POST, id: String(id), content: content)
        case .consume:
            return try await call(.stockProductWithIDConsume, method: .POST, id: String(id), content: content)
        case .inventory:
            return try await call(.stockProductWithIDInventory, method: .POST, id: String(id), content: content)
        case .open:
            return try await call(.stockProductWithIDOpen, method: .POST, id: String(id), content: content)
        case .transfer:
            return try await call(.stockProductWithIDTransfer, method: .POST, id: String(id), content: content)
        }
    }

    /// Copies a product with its own unit conversions (Grocy 4.7.1). The copy is named "Copy of …" in the server's language.
    func copyProduct(id: Int) async throws -> SuccessfulCreationMessage {
        return try await call(.stockProductWithIDCopy, method: .POST, id: String(id))
    }

    func mergeProducts(keepID: Int, removeID: Int) async throws {
        return try await callEmptyResponse(.stockProductMergeWithIDs, method: .POST, id: "\(keepID),\(removeID)")
    }

    func undoBookingWithID(id: Int) async throws {
        return try await callEmptyResponse(.stockBookingWithIdUndo, method: .POST, id: String(id))
    }

    func externalBarcodeLookup(barcode: String) async throws -> ExternalBarcodeLookup? {
        return try await call(.stockBarcodeExternalLookup, method: .GET, id: barcode)
    }

    // MARK: - SHOPPING LIST

    func shoppingListAddItem(content: Data) async throws {
        try await callEmptyResponse(.objectsEntity, method: .POST, object: .shopping_list, content: content)
    }

    func shoppingListAddProduct(content: Data) async throws {
        try await callEmptyResponse(.stockShoppingListAddProduct, method: .POST, content: content)
    }

    func shoppingListAction(content: Data, actionType: ShoppingListActionType) async throws {
        switch actionType {
        case .clear:
            return try await callEmptyResponse(.stockShoppingListClear, method: .POST, content: content)
        case .clearDone:
            return try await callEmptyResponse(.stockShoppingListClear, method: .POST, content: content)
        case .addExpired:
            return try await callEmptyResponse(.stockShoppingListAddExpired, method: .POST, content: content)
        case .addMissing:
            return try await callEmptyResponse(.stockShoppingListAddMissing, method: .POST, content: content)
        case .addOverdue:
            return try await callEmptyResponse(.stockShoppingListAddOverdue, method: .POST, content: content)
        }
    }

    /// Copies a shopping list with its items (Grocy 4.8.0). The copy is named "Copy of …" in the server's language.
    func shoppingListCopy(content: Data) async throws -> SuccessfulCreationMessage {
        return try await call(.stockShoppingListCopy, method: .POST, content: content)
    }

    /// Prints the shopping list on the server's thermal printer (feature flag `THERMAL_PRINTER`).
    func printShoppingListThermal(shoppingListID: Int, printHeader: Bool) async throws {
        try await callEmptyResponse(.printShoppingListThermal, method: .GET, queries: ["list=\(shoppingListID)", "printHeader=\(printHeader)"])
    }

    // MARK: - Master Data

    func getObject<T: Codable>(object: ObjectEntities) async throws -> T {
        return try await call(.objectsEntity, method: .GET, object: object)
    }

    func getObjectData(object: ObjectEntities) async throws -> Data {
        let hassIngressToken = try await currentHassIngressToken()
        return try await callAPIData(.objectsEntity, method: .GET, object: object, hassIngressToken: hassIngressToken)
    }

    func getAdditionalData(_ entity: AdditionalEntities, dueSoonDays: Int?) async throws -> Data {
        let endpoint: Endpoint =
            switch entity {
            case .stock: .stock
            case .volatileStock: .stockVolatile
            case .users: .users
            case .current_user: .user
            case .user_settings: .userSettings
            case .recipeFulfillments: .recipesFulfillment
            case .chores: .chores
            case .batteries: .batteries
            case .system_info: .systemInfo
            case .system_db_changed_time: .systemDBChangedTime
            case .system_config: .systemConfig
            }
        let hassIngressToken = try await currentHassIngressToken()
        return try await callAPIData(
            endpoint,
            method: .GET,
            queries: dueSoonDays.map { ["due_soon_days=\($0)"] },
            hassIngressToken: hassIngressToken
        )
    }

    func postObject<T: Codable>(object: ObjectEntities, content: Data) async throws -> T {
        return try await call(.objectsEntity, method: .POST, object: object, content: content)
    }

    func getObjectWithID<T: Codable>(object: ObjectEntities, id: Int) async throws -> T {
        return try await call(.objectsEntityWithID, method: .GET, object: object, id: String(id))
    }

    func putObjectWithID(object: ObjectEntities, id: Int, content: Data) async throws {
        return try await callEmptyResponse(.objectsEntityWithID, method: .PUT, object: object, id: String(id), content: content)
    }

    func deleteObjectWithID(object: ObjectEntities, id: Int) async throws {
        return try await callEmptyResponse(.objectsEntityWithID, method: .DELETE, object: object, id: String(id))
    }

    // MARK: - Userfields

    func getUserfieldValues(entity: String, objectID: String) async throws -> UserfieldValues {
        return try await call(.userfieldsEntity, method: .GET, id: "\(entity)/\(objectID)")
    }

    func putUserfieldValues(entity: String, objectID: String, content: Data) async throws {
        return try await callEmptyResponse(.userfieldsEntity, method: .PUT, id: "\(entity)/\(objectID)", content: content)
    }

    // MARK: - Files
    func getFile(fileName: String, groupName: String, bestFitHeight: Int? = nil, bestFitWidth: Int? = nil) async throws -> Data {
        return try await callGetFileData(
            .filesGroupFilename,
            fileName: fileName,
            groupName: groupName,
            bestFitHeight: bestFitHeight,
            bestFitWidth: bestFitWidth
        )
    }

    /// Downloads a file as stored, e.g. a PDF, without converting it to a picture.
    func getFileUnmodified(fileName: String, groupName: String) async throws -> Data {
        return try await callGetFileData(.filesGroupFilename, fileName: fileName, groupName: groupName, servedAsPicture: false)
    }

    func putFileData(fileData: Data, fileName: String, groupName: String) async throws {
        return try await callUploadFileData(.filesGroupFilename, fileData: fileData, fileName: fileName, groupName: groupName)
    }

    func deleteFile(fileName: String, groupName: String) async throws {
        return try await callEmptyResponse(.filesGroupFilename, method: .DELETE, fileName: fileName, groupName: groupName)
    }

    // MARK: - Tasks
    func taskComplete(taskID: Int, content: Data) async throws {
        try await callEmptyResponse(.taskWithIDComplete, method: .POST, id: String(taskID), content: content)
    }
    func taskUndo(taskID: Int) async throws {
        return try await callEmptyResponse(.taskWithIDUndo, method: .POST, id: String(taskID))
    }
}
