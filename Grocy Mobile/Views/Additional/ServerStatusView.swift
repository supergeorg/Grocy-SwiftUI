//
//  ServerStatusView.swift
//  Grocy Mobile
//

import SwiftUI

extension ConnectionProblem {
    var title: LocalizedStringKey {
        switch self {
        case .offline: "No internet connection"
        case .serverUnreachable: "Server not reachable"
        case .serverError: "Server error"
        }
    }

    var symbol: String {
        switch self {
        case .offline: MySymbols.offline
        case .serverUnreachable: MySymbols.serverUnreachable
        case .serverError: MySymbols.warning
        }
    }
}

/// Says that the server can't be used right now and how old the shown data is; tapping it tries again. Otherwise it shows how
/// far loading is, when that takes a while (`LoadProgress`).
///
/// Small and out of the way, but shown on every screen for as long as the problem lasts: in the tab bar's accessory
/// (`serverStatusAccessory()`) or at the bottom of the sidebar (`serverStatusBar()`).
/// The app also tries again by itself every 30 seconds, when the network comes back and when it becomes active.
struct ServerStatusView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    @State private var isRetrying = false

    var body: some View {
        // A problem is more important than what is still loading.
        if grocyVM.connectionProblem == nil {
            LoadProgressView(progress: grocyVM.loadProgress)
        } else if let problem = grocyVM.connectionProblem {
            Button {
                Task {
                    isRetrying = true
                    await grocyVM.checkServerConnection()
                    isRetrying = false
                }
            } label: {
                HStack(spacing: Spacing.small) {
                    Image(systemName: problem.symbol)
                        .foregroundStyle(Color(.GrocyColors.grocyRed))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(problem.title)
                            .font(.subheadline.weight(.semibold))
                        // Updates itself, so "2 minutes ago" doesn't stand still.
                        TimelineView(.everyMinute) { _ in
                            Group {
                                if let lastContact = grocyVM.lastServerContact {
                                    Text("Updated \(lastContact, format: .relative(presentation: .named))")
                                } else {
                                    Text("Showing saved data")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isRetrying ? MySymbols.progress : MySymbols.reload)
                        .symbolEffect(.variableColor.iterative, isActive: isRetrying)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Tries to reach the server again"))
        }
    }
}

extension View {
    #if os(iOS)
        /// Shows the server status in the tab bar's accessory while there's a connection problem or loading takes a while,
        /// and nothing otherwise.
        func serverStatusAccessory() -> some View {
            modifier(ServerStatusAccessoryModifier())
        }
    #endif

    /// Shows the server status in a glass capsule below the content while there's a connection problem or loading takes a
    /// while, for the sidebar navigation (iPad, iPhone and Mac), which has no tab bar.
    func serverStatusBar(isEnabled: Bool = true) -> some View {
        modifier(ServerStatusBarModifier(isEnabled: isEnabled))
    }
}

/// A small bar that says what is loading and how far it is, while the stored data stays usable.
private struct LoadProgressView: View {
    let progress: LoadProgress

    var body: some View {
        ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1))) {
            HStack(spacing: Spacing.small) {
                Text("Loading…")
                    .font(.subheadline.weight(.semibold))
                if let title = progress.current?.title {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text("\(progress.completed) of \(progress.total)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

extension LoadedEntity {
    /// The name shown while it's loading.
    fileprivate var title: LocalizedStringKey? {
        switch self {
        case .object(.products): "Products"
        case .object(.product_barcodes): "Barcodes"
        case .object(.product_groups): "Product groups"
        case .object(.locations), .object(.stock_current_locations): "Locations"
        case .object(.shopping_locations): "Stores"
        case .object(.quantity_units), .object(.quantity_unit_conversions): "Quantity units"
        case .object(.shopping_list), .object(.shopping_lists): "Shopping list"
        case .object(.recipes), .additional(.recipeFulfillments): "Recipes"
        case .object(.recipes_pos), .object(.recipes_pos_resolved), .object(.recipes_nestings): "Ingredients"
        case .object(.meal_plan): "Meal plan"
        case .object(.meal_plan_sections): "Meal plan sections"
        case .object(.stock): "Stock entries"
        case .object(.stock_log): "Stock journal"
        case .object(.products_last_purchased): "Last purchased"
        case .object(.products_average_price): "Average price"
        case .object(.chores), .additional(.chores): "Chores"
        case .object(.chores_log): "Chores journal"
        case .object(.batteries), .additional(.batteries): "Batteries"
        case .object(.battery_charge_cycles): "Batteries journal"
        case .object(.tasks): "Tasks"
        case .object(.task_categories): "Task categories"
        case .object(.equipment): "Equipment"
        case .object(.userfields): "Userfields"
        case .object(.userentities), .object(.userobjects): "User entities"
        case .additional(.stock), .additional(.volatileStock): "Stock"
        case .additional(.user_settings), .additional(.system_config): "Settings"
        case .additional(.users), .additional(.current_user), .additional(.system_info), .additional(.system_db_changed_time): nil
        }
    }
}

extension GrocyViewModel {
    /// Read only by the modifiers below, so a change redraws them and not the navigation they're used in.
    fileprivate var showsServerStatus: Bool {
        connectionProblem != nil || loadProgress.isVisible
    }
}

#if os(iOS)
    private struct ServerStatusAccessoryModifier: ViewModifier {
        @Environment(GrocyViewModel.self) private var grocyVM

        func body(content: Content) -> some View {
            content.tabViewBottomAccessory(isEnabled: grocyVM.showsServerStatus) {
                ServerStatusView()
                    .padding(.horizontal, Spacing.large)
            }
        }
    }
#endif

private struct ServerStatusBarModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(GrocyViewModel.self) private var grocyVM
    let isEnabled: Bool

    func body(content: Content) -> some View {
        let isShown = isEnabled && grocyVM.showsServerStatus
        // A bar of the navigation layer, so the system draws the scroll edge effect under it.
        return content.safeAreaBar(edge: .bottom) {
            if isShown {
                ServerStatusView()
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.small)
                    // Interactive: tapping the capsule tries again, so the glass reacts to the touch.
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, Spacing.large)
                    .padding(.bottom, Spacing.small)
                    // Without an animation under Reduce Motion, so it appears without moving.
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: isShown)
    }
}

#Preview(traits: .previewData) {
    ServerStatusView()
        .padding()
}
