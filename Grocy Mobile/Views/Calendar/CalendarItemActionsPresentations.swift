//
//  CalendarItemActionsPresentations.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 01.12.26.
//

import SwiftUI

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
