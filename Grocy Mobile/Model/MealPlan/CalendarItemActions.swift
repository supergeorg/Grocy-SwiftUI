//
//  CalendarItemActions.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import Foundation
import Observation

/// The actions on meal plan entries and tasks that need a confirmation, a form or the server, shared by the calendar
/// and the meal plan, so both do the same. The context menus set what's pending; `calendarItemActions(_:)` shows it.
@Observable
final class CalendarItemActions {
    /// A meal plan entry with the title it's shown with.
    struct Meal: Identifiable {
        var entry: MealPlanEntry
        var title: String
        var id: Int { entry.id }
    }

    var mealToEdit: Meal? = nil
    var mealToDelete: Meal? = nil
    var mealToConsume: Meal? = nil
    var mealToAddToShoppingList: Meal? = nil
    var taskToDelete: GrocyTask? = nil
    var errorMessage: String? = nil
    var successCount: Int = 0

    /// Carries out an action of a meal plan entry's context menu, as the meal plan does: recipes ask first.
    func perform(_ action: MealPlanEntryAction, on meal: Meal, shoppingListID: Int?, grocyVM: GrocyViewModel) {
        switch action {
        case .edit:
            mealToEdit = meal
        case .toggleDone:
            Task { await setDone(!meal.entry.done, for: meal.entry, grocyVM: grocyVM) }
        case .consume:
            if meal.entry.type == .recipe {
                mealToConsume = meal
            } else {
                Task { await consumeProduct(of: meal.entry, grocyVM: grocyVM) }
            }
        case .addToShoppingList:
            if meal.entry.type == .recipe {
                mealToAddToShoppingList = meal
            } else {
                Task { await addProductToShoppingList(meal.entry, listID: shoppingListID, grocyVM: grocyVM) }
            }
        case .delete:
            mealToDelete = meal
        }
    }

    private func handle(_ error: Error, _ message: String) {
        GrocyLogger.error("\(message) \(error)")
        errorMessage = (error as? APIError)?.displayMessage ?? error.localizedDescription
    }

    /// Reloads what a change on the server touched. Grocy's change time has a one-second resolution, so a change in the
    /// same second as the last sync would otherwise be skipped.
    private func reloadMealPlan(stockChanged: Bool = false, grocyVM: GrocyViewModel) async {
        grocyVM.timeStampsObjects[.meal_plan] = nil
        grocyVM.timeStampsObjects[.recipes] = nil
        grocyVM.timeStampsAdditionalObjects[.recipeFulfillments] = nil
        var additional: [AdditionalEntities] = [.recipeFulfillments]
        if stockChanged {
            grocyVM.timeStampsAdditionalObjects[.stock] = nil
            additional.append(.stock)
        }
        await grocyVM.requestData(objects: [.meal_plan, .recipes], additionalObjects: additional)
    }

    func setDone(_ done: Bool, for entry: MealPlanEntry, grocyVM: GrocyViewModel) async {
        do {
            try await grocyVM.putMDObjectWithID(object: .meal_plan, id: entry.id, content: MealPlanDoneModel(done: done))
            GrocyLogger.info("Marking meal plan entry as \(done ? "done" : "not done") was successful.")
            // Shown at once; the sync confirms it.
            entry.done = done
            successCount += 1
            await reloadMealPlan(grocyVM: grocyVM)
        } catch {
            handle(error, "Marking meal plan entry failed.")
        }
    }

    func consumeRecipe(shadowRecipeID: Int, of entry: MealPlanEntry, grocyVM: GrocyViewModel) async {
        do {
            try await grocyVM.consumeRecipe(recipeID: shadowRecipeID)
            try await grocyVM.putMDObjectWithID(object: .meal_plan, id: entry.id, content: MealPlanDoneModel(done: true))
            GrocyLogger.info("Consuming meal plan recipe was successful.")
            successCount += 1
            await reloadMealPlan(stockChanged: true, grocyVM: grocyVM)
        } catch {
            handle(error, "Consuming meal plan recipe failed.")
        }
    }

    func consumeProduct(of entry: MealPlanEntry, grocyVM: GrocyViewModel) async {
        guard let productID = entry.productID else { return }
        do {
            try await grocyVM.postStockObject(id: productID, stockModePost: .consume, content: ProductConsume(amount: entry.productAmount))
            try await grocyVM.putMDObjectWithID(object: .meal_plan, id: entry.id, content: MealPlanDoneModel(done: true))
            GrocyLogger.info("Consuming meal plan product was successful.")
            successCount += 1
            await reloadMealPlan(stockChanged: true, grocyVM: grocyVM)
        } catch {
            handle(error, "Consuming meal plan product failed.")
        }
    }

    func addMissingProducts(ofRecipe recipeID: Int, grocyVM: GrocyViewModel) async {
        await addMissingProducts(ofRecipes: [recipeID], grocyVM: grocyVM)
    }

    /// Puts the missing products of the recipes on the shopping list, e.g. of the meal plan's day or week recipes.
    func addMissingProducts(ofRecipes recipeIDs: [Int], grocyVM: GrocyViewModel) async {
        do {
            for recipeID in recipeIDs {
                try await grocyVM.addNotFulfilledProductsToShoppinglist(recipeID: recipeID, content: RecipeAddToShLModel())
            }
            GrocyLogger.info("Adding missing meal plan products to the shopping list was successful.")
            successCount += 1
            grocyVM.timeStampsObjects[.shopping_list] = nil
            await grocyVM.requestData(objects: [.shopping_list])
            await reloadMealPlan(grocyVM: grocyVM)
        } catch {
            handle(error, "Adding missing meal plan products to the shopping list failed.")
        }
    }

    func addProductToShoppingList(_ entry: MealPlanEntry, listID: Int?, grocyVM: GrocyViewModel) async {
        guard let productID = entry.productID else { return }
        do {
            let content = ShoppingListAddProductModel(productID: productID, listID: listID ?? 1, productAmount: entry.productAmount, note: nil)
            try await grocyVM.addProductToShoppingList(content: content)
            GrocyLogger.info("Adding meal plan product to the shopping list was successful.")
            successCount += 1
            grocyVM.timeStampsObjects[.shopping_list] = nil
            await grocyVM.requestData(objects: [.shopping_list])
        } catch {
            handle(error, "Adding meal plan product to the shopping list failed.")
        }
    }

    func deleteMeal(_ entry: MealPlanEntry, grocyVM: GrocyViewModel) async {
        do {
            try await grocyVM.deleteMDObject(object: .meal_plan, id: entry.id)
            GrocyLogger.info("Deleting meal plan entry was successful.")
            await reloadMealPlan(grocyVM: grocyVM)
        } catch {
            handle(error, "Deleting meal plan entry failed.")
        }
    }

    /// Copies a day's entries to another day, not done, as the Grocy web app does.
    /// - Returns: Whether all of them were copied.
    func copyDay(_ sourceDay: Date, to targetDay: Date, entries: MealPlanEntries, grocyVM: GrocyViewModel) async -> Bool {
        let dayName = MealPlanNames.dayName(for: sourceDay)
        let sourceEntries = entries.filter { MealPlanNames.dayName(for: $0.day) == dayName }
        var usedIDs = Set(entries.map(\.id))
        do {
            // Reloaded first, so new IDs don't collide with entries added elsewhere.
            await grocyVM.requestData(objects: [.meal_plan])
            usedIDs.formUnion(grocyVM.mealPlan.map(\.id))
            for sourceEntry in sourceEntries {
                var nextID = 1
                while usedIDs.contains(nextID) { nextID += 1 }
                usedIDs.insert(nextID)
                let copy = MealPlanEntry(copying: sourceEntry)
                copy.id = nextID
                copy.day = targetDay
                copy.done = false
                _ = try await grocyVM.postMDObject(object: .meal_plan, content: copy)
            }
            GrocyLogger.info("Copying meal plan day was successful.")
            successCount += 1
            await reloadMealPlan(grocyVM: grocyVM)
            return true
        } catch {
            handle(error, "Copying meal plan day failed.")
            await reloadMealPlan(grocyVM: grocyVM)
            return false
        }
    }

    func deleteTask(_ task: GrocyTask, grocyVM: GrocyViewModel) async {
        do {
            try await grocyVM.deleteMDObject(object: .tasks, id: task.id)
            GrocyLogger.info("Deleting task was successful.")
            grocyVM.timeStampsObjects[.tasks] = nil
            await grocyVM.requestData(objects: [.tasks])
        } catch {
            handle(error, "Deleting task failed.")
        }
    }
}

