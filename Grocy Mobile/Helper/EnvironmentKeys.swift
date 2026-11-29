//
//  EnvironmentKeys.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 20.11.25.
//

import SwiftData
import SwiftUI

struct ProfileModelContextKey: EnvironmentKey {
    static let defaultValue: ModelContext? = nil
}

struct ProfileModelContainerKey: EnvironmentKey {
    static let defaultValue: ModelContainer? = nil
}

extension EnvironmentValues {
    var profileModelContext: ModelContext? {
        get { self[ProfileModelContextKey.self] }
        set { self[ProfileModelContextKey.self] = newValue }
    }

    var profileModelContainer: ModelContainer? {
        get { self[ProfileModelContainerKey.self] }
        set { self[ProfileModelContainerKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Pushes a value onto the surrounding navigation stack's path, like a `NavigationLink(value:)`, for screens that
    /// open a value without a link (a double click in a Mac table, a copied product). A view pushed with
    /// `navigationDestination(item:)` isn't on the path, so value links inside it (the product form's sub-pages)
    /// wouldn't open. Nil outside a stack with a path.
    @Entry var pushNavigationValue: ((any Hashable) -> Void)? = nil
}

func isRunningOnSimulator() -> Bool {
    #if targetEnvironment(simulator)
        return true
    #else
        return false
    #endif
}
