//
//  SyncedModel.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 23.12.26.
//

import Foundation
import SwiftData

/// A model that `SwiftDataSynchronizer` compares with the server's answer, so it only writes what changed: every save
/// makes the views' queries fetch again, and writing thousands of unchanged objects blocked the app for seconds (#390).
nonisolated protocol ContentComparable: PersistentModel, Codable {
    /// Whether both objects have the same values on the server.
    ///
    /// Not simply `==`: a model that doesn't implement `==` gets SwiftData's, which compares the objects' identity, so a
    /// decoded object never equals the stored one. And SwiftUI uses `==` too, also with objects a sync has deleted, whose
    /// attributes can't be read anymore.
    func hasSameContent(as other: Self) -> Bool
}

/// A model of a collection, which `SwiftDataSynchronizer.syncPersistentCollection` matches with the stored objects.
nonisolated protocol SyncedModel: ContentComparable {
    /// What identifies the object on the server. Several objects can share a key; they're matched by their content then.
    var syncKey: [Int] { get }
    /// Whether the server has no usable ID, so each decoded object gets a new `id`. A changed object then replaces the
    /// stored one, as inserting it doesn't update the stored row.
    static var hasGeneratedID: Bool { get }
}

nonisolated extension SyncedModel {
    static var hasGeneratedID: Bool { false }
}

// MARK: - Models whose `==` compares their content

nonisolated extension MDLocation: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDLocation) -> Bool { self == other }
}

nonisolated extension MDStore: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDStore) -> Bool { self == other }
}

nonisolated extension MDQuantityUnit: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDQuantityUnit) -> Bool { self == other }
}

nonisolated extension MDQuantityUnitConversion: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDQuantityUnitConversion) -> Bool { self == other }
}

nonisolated extension MDProductGroup: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDProductGroup) -> Bool { self == other }
}

nonisolated extension MDProduct: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDProduct) -> Bool { self == other }
}

nonisolated extension MDProductBarcode: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDProductBarcode) -> Bool { self == other }
}

nonisolated extension MDBattery: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDBattery) -> Bool { self == other }
}

nonisolated extension MDEquipment: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDEquipment) -> Bool { self == other }
}

nonisolated extension MDMealPlanSection: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MDMealPlanSection) -> Bool { self == other }
}

nonisolated extension MealPlanEntry: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: MealPlanEntry) -> Bool { self == other }
}

nonisolated extension Battery: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: Battery) -> Bool { self == other }
}

nonisolated extension BatteryChargeCycle: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: BatteryChargeCycle) -> Bool { self == other }
}

nonisolated extension ShoppingListItem: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: ShoppingListItem) -> Bool { self == other }
}

nonisolated extension ShoppingListDescription: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: ShoppingListDescription) -> Bool { self == other }
}

nonisolated extension StockJournalEntry: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: StockJournalEntry) -> Bool { self == other }
}

nonisolated extension GrocyUser: SyncedModel {
    var syncKey: [Int] { [id] }
    func hasSameContent(as other: GrocyUser) -> Bool { self == other }
}

// MARK: - Models without their own `==`

nonisolated extension StockEntry: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: StockEntry) -> Bool {
        id == other.id && productID == other.productID && amount == other.amount && bestBeforeDate == other.bestBeforeDate
            && purchasedDate == other.purchasedDate && stockID == other.stockID && price == other.price
            && stockEntryOpen == other.stockEntryOpen && openedDate == other.openedDate && locationID == other.locationID
            && storeID == other.storeID && note == other.note && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension MDTaskCategory: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: MDTaskCategory) -> Bool {
        id == other.id && name == other.name && active == other.active && mdTaskCategoryDescription == other.mdTaskCategoryDescription
            && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension GrocyTask: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: GrocyTask) -> Bool {
        id == other.id && name == other.name && taskDescription == other.taskDescription && dueDate == other.dueDate && done == other.done
            && doneTimestamp == other.doneTimestamp && categoryID == other.categoryID && assignedToUserID == other.assignedToUserID
            && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension MDChore: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: MDChore) -> Bool {
        // In parts, so the compiler can type-check it in reasonable time.
        let sameSchedule =
            periodType == other.periodType && periodDays == other.periodDays && periodConfig == other.periodConfig
            && periodInterval == other.periodInterval && trackDateOnly == other.trackDateOnly && rollover == other.rollover
            && startDate == other.startDate && rescheduledDate == other.rescheduledDate
        let sameAssignment =
            assignmentType == other.assignmentType && assignmentConfig == other.assignmentConfig
            && nextExecutionAssignedToUserID == other.nextExecutionAssignedToUserID
            && rescheduledNextExecutionAssignedToUserID == other.rescheduledNextExecutionAssignedToUserID
        let sameProduct =
            consumeProductOnExecution == other.consumeProductOnExecution && productID == other.productID && productAmount == other.productAmount
        return id == other.id && name == other.name && mdChoreDescription == other.mdChoreDescription && active == other.active
            && rowCreatedTimestamp == other.rowCreatedTimestamp && sameSchedule && sameAssignment && sameProduct
    }
}

nonisolated extension Chore: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: Chore) -> Bool {
        id == other.id && choreID == other.choreID && choreName == other.choreName && lastTrackedTime == other.lastTrackedTime
            && nextEstimatedExecutionTime == other.nextEstimatedExecutionTime && trackDateOnly == other.trackDateOnly
            && nextExecutionAssignedToUserID == other.nextExecutionAssignedToUserID && isRescheduled == other.isRescheduled
            && isReassigned == other.isReassigned
    }
}

nonisolated extension ChoreLogEntry: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: ChoreLogEntry) -> Bool {
        id == other.id && choreID == other.choreID && trackedTime == other.trackedTime && doneByUserID == other.doneByUserID
            && undone == other.undone && undoneTimestamp == other.undoneTimestamp && skipped == other.skipped
            && scheduledExecutionTime == other.scheduledExecutionTime && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension Recipe: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: Recipe) -> Bool {
        id == other.id && name == other.name && recipeDescription == other.recipeDescription && pictureFileName == other.pictureFileName
            && baseServings == other.baseServings && desiredServings == other.desiredServings
            && notCheckShoppinglist == other.notCheckShoppinglist && type == other.type && productID == other.productID
            && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension RecipeNesting: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: RecipeNesting) -> Bool {
        id == other.id && recipeID == other.recipeID && includesRecipeID == other.includesRecipeID && servings == other.servings
            && rowCreatedTimestamp == other.rowCreatedTimestamp
    }
}

nonisolated extension RecipePos: SyncedModel {
    var syncKey: [Int] { [id] }

    func hasSameContent(as other: RecipePos) -> Bool {
        let sameAmount =
            amount == other.amount && quID == other.quID && variableAmount == other.variableAmount && priceFactor == other.priceFactor
            && roundUp == other.roundUp
        return id == other.id && recipeID == other.recipeID && productID == other.productID && note == other.note
            && onlyCheckSingleUnitInStock == other.onlyCheckSingleUnitInStock && ingredientGroup == other.ingredientGroup
            && notCheckStockFulfillment == other.notCheckStockFulfillment && rowCreatedTimestamp == other.rowCreatedTimestamp && sameAmount
    }
}

// MARK: - Models with a generated ID

nonisolated extension StockLocation: SyncedModel {
    static var hasGeneratedID: Bool { true }
    // The view's own `id` is the same dummy for every row.
    var syncKey: [Int] { [productID, locationID] }
    func hasSameContent(as other: StockLocation) -> Bool { self == other }
}

nonisolated extension RecipeFulfilment: SyncedModel {
    static var hasGeneratedID: Bool { true }
    var syncKey: [Int] { [recipeID] }

    func hasSameContent(as other: RecipeFulfilment) -> Bool {
        equalID == other.equalID && recipeID == other.recipeID && needFulfilled == other.needFulfilled
            && needFulfilledWithShoppingList == other.needFulfilledWithShoppingList && missingProductsCount == other.missingProductsCount
            && costs == other.costs && costsPerServing == other.costsPerServing && calories == other.calories && dueScore == other.dueScore
            && productNamesCommaSeparated == other.productNamesCommaSeparated
    }
}

nonisolated extension RecipePosResolvedElement: SyncedModel {
    static var hasGeneratedID: Bool { true }
    // A nested recipe's ingredients appear once per recipe that includes it.
    var syncKey: [Int] { [recipeID, recipePosID, childRecipeID, productID] }

    func hasSameContent(as other: RecipePosResolvedElement) -> Bool {
        let sameIDs =
            notRealId == other.notRealId && recipeID == other.recipeID && recipePosID == other.recipePosID && productID == other.productID
            && quID == other.quID && childRecipeID == other.childRecipeID && productIDEffective == other.productIDEffective
        let sameAmounts =
            recipeAmount == other.recipeAmount && stockAmount == other.stockAmount && missingAmount == other.missingAmount
            && amountOnShoppingList == other.amountOnShoppingList && costs == other.costs && calories == other.calories
            && dueScore == other.dueScore && recipeVariableAmount == other.recipeVariableAmount
        let sameFlags =
            needFulfilled == other.needFulfilled && needFulfilledWithShoppingList == other.needFulfilledWithShoppingList
            && isNestedRecipePos == other.isNestedRecipePos && onlyCheckSingleUnitInStock == other.onlyCheckSingleUnitInStock
            && productActive == other.productActive
        let sameTexts =
            ingredientGroup == other.ingredientGroup && productGroup == other.productGroup && recipeType == other.recipeType
            && note == other.note && productName == other.productName
        return sameIDs && sameAmounts && sameFlags && sameTexts
    }
}

// MARK: - Single objects

nonisolated extension VolatileStock: ContentComparable {
    func hasSameContent(as other: VolatileStock) -> Bool {
        Self.sameProducts(dueProducts, other.dueProducts)
            && Self.sameProducts(overdueProducts, other.overdueProducts)
            && Self.sameProducts(expiredProducts, other.expiredProducts)
            && Self.sameMissingProducts(missingProducts, other.missingProducts)
    }

    // Sorted, because SwiftData doesn't keep the order of a relationship.
    private static func sameProducts(_ lhs: [VolatileStockElement], _ rhs: [VolatileStockElement]) -> Bool {
        lhs.count == rhs.count
            && zip(lhs.sorted { $0.productID < $1.productID }, rhs.sorted { $0.productID < $1.productID }).allSatisfy { $0 == $1 }
    }

    private static func sameMissingProducts(_ lhs: [VolatileStockProductMissing], _ rhs: [VolatileStockProductMissing]) -> Bool {
        lhs.count == rhs.count
            && zip(lhs.sorted { $0.productID < $1.productID }, rhs.sorted { $0.productID < $1.productID }).allSatisfy { first, second in
                first.productID == second.productID && first.name == second.name && first.amountMissing == second.amountMissing
                    && first.isPartlyInStock == second.isPartlyInStock
            }
    }
}

nonisolated extension SystemConfig: ContentComparable {
    func hasSameContent(as other: SystemConfig) -> Bool { hasSameJSON(self, other) }
}

nonisolated extension GrocyUserSettings: ContentComparable {
    func hasSameContent(as other: GrocyUserSettings) -> Bool { hasSameJSON(self, other) }
}

/// Compares the encoded values: these two have over fifty settings each, and there's only one object of each.
nonisolated private func hasSameJSON<T: Encodable>(_ lhs: T, _ rhs: T) -> Bool {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    guard let lhsData = try? encoder.encode(lhs), let rhsData = try? encoder.encode(rhs) else { return false }
    return lhsData == rhsData
}
