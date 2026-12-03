//
//  GrocyViewModel+Consume.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 03.12.26.
//

import Foundation
import SwiftData

extension GrocyViewModel {
    /// Consumes a product and then applies the user's "Automatically add products that are below their defined min. stock
    /// amount to the shopping list" setting, as Grocy's web app does after each consume. Every consume goes through here,
    /// so the form, the row actions, the stock entries, the calendar and the meal plan all follow the setting.
    /// - Returns: The error of adding the missing products, when the consume worked but that failed. The consume is booked then.
    @discardableResult
    func consumeProduct(id productID: Int, _ consume: ProductConsume) async throws -> Error? {
        try await postStockObject(id: productID, stockModePost: .consume, content: consume)
        return await addMissingProductsIfEnabled()
    }

    /// Adds the products below their min. stock amount to the chosen shopping list, if the user turned that on.
    /// - Returns: The error, if adding them failed.
    func addMissingProductsIfEnabled() async -> Error? {
        let settings = userSettings ?? (try? modelContext.fetch(FetchDescriptor<GrocyUserSettings>()).first)
        guard settings?.shoppingListAutoAddBelowMinStockAmount == true,
            let listID = settings?.shoppingListAutoAddBelowMinStockAmountListID
        else { return nil }
        do {
            try await shoppingListAction(content: ShoppingListAction(listID: listID), actionType: .addMissing)
            await requestData(objects: [.shopping_list])
            return nil
        } catch {
            GrocyLogger.error("Adding the products below min. stock to the shopping list failed. \(error)")
            return error
        }
    }
}
