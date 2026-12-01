//
//  CalendarItemActions.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

/// The calendar's actions on meal plan entries and tasks that need a confirmation, a form or the server: the same as
/// in the meal plan and the tasks list. The context menus set what's pending; `calendarItemActions(_:)` shows it.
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

    private func consumeProduct(of entry: MealPlanEntry, grocyVM: GrocyViewModel) async {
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
        do {
            try await grocyVM.addNotFulfilledProductsToShoppinglist(recipeID: recipeID, content: RecipeAddToShLModel())
            GrocyLogger.info("Adding missing meal plan products to the shopping list was successful.")
            successCount += 1
            grocyVM.timeStampsObjects[.shopping_list] = nil
            await grocyVM.requestData(objects: [.shopping_list])
            await reloadMealPlan(grocyVM: grocyVM)
        } catch {
            handle(error, "Adding missing meal plan products to the shopping list failed.")
        }
    }

    private func addProductToShoppingList(_ entry: MealPlanEntry, listID: Int?, grocyVM: GrocyViewModel) async {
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

extension View {
    /// The confirmations, the meal plan entry form and the errors of the calendar's actions.
    func calendarItemActions(_ actions: CalendarItemActions, lookup: MealPlanLookup) -> some View {
        modifier(CalendarItemActionsPresentations(actions: actions, lookup: lookup))
    }
}

private struct CalendarItemActionsPresentations: ViewModifier {
    @Bindable var actions: CalendarItemActions
    var lookup: MealPlanLookup

    @Environment(GrocyViewModel.self) private var grocyVM

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<CalendarItemActions, Value?>) -> Binding<Bool> {
        Binding(get: { actions[keyPath: keyPath] != nil }, set: { if !$0 { actions[keyPath: keyPath] = nil } })
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: $actions.mealToEdit) { meal in
                NavigationStack {
                    MealPlanEntryFormView(existingEntry: meal.entry)
                }
                .presentationSizing(.form)
            }
            .alert(
                "Are you sure you want to delete \"\(actions.mealToDelete?.title ?? "")\" from the meal plan?",
                isPresented: binding(\.mealToDelete),
                presenting: actions.mealToDelete,
                actions: { meal in
                    Button("Cancel", role: .cancel) {}
                    // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                    Button("Delete") {
                        Task { await actions.deleteMeal(meal.entry, grocyVM: grocyVM) }
                    }
                },
                message: { _ in
                    Text("This can't be undone.")
                }
            )
            .alert(
                "Are you sure you want to consume all ingredients needed by recipe \"\(actions.mealToConsume?.title ?? "")\"?",
                isPresented: binding(\.mealToConsume),
                presenting: actions.mealToConsume,
                actions: { meal in
                    Button("Cancel", role: .cancel) {}
                    Button("Consume") {
                        if let shadowRecipeID = lookup.shadowRecipeID(of: meal.entry) {
                            Task { await actions.consumeRecipe(shadowRecipeID: shadowRecipeID, of: meal.entry, grocyVM: grocyVM) }
                        }
                    }
                },
                message: { _ in
                    Text("For ingredients that are only partially in stock, the in stock amount will be consumed.")
                }
            )
            .alert(
                "Are you sure you want to put all missing ingredients for recipe \"\(actions.mealToAddToShoppingList?.title ?? "")\" on the shopping list?",
                isPresented: binding(\.mealToAddToShoppingList),
                presenting: actions.mealToAddToShoppingList,
                actions: { meal in
                    Button("Cancel", role: .cancel) {}
                    Button("Add") {
                        if let shadowRecipeID = lookup.shadowRecipeID(of: meal.entry) {
                            Task { await actions.addMissingProducts(ofRecipe: shadowRecipeID, grocyVM: grocyVM) }
                        }
                    }
                }
            )
            .alert(
                "Are you sure you want to delete task \"\(actions.taskToDelete?.name ?? "")\"?",
                isPresented: binding(\.taskToDelete),
                presenting: actions.taskToDelete,
                actions: { task in
                    Button("Cancel", role: .cancel) {}
                    // No destructive role: the person chose to delete, this button carries out their intent (HIG).
                    Button("Delete") {
                        Task { await actions.deleteTask(task, grocyVM: grocyVM) }
                    }
                },
                message: { _ in
                    Text("This can't be undone.")
                }
            )
            .alert(
                "Error",
                isPresented: binding(\.errorMessage),
                actions: {
                    Button("OK", role: .cancel) {}
                },
                message: {
                    Text(actions.errorMessage ?? "")
                }
            )
            .sensoryFeedback(.success, trigger: actions.successCount)
    }
}
