//
//  AppSidebarNavigation.swift
//  Grocy Mobile
//
//  Created by Georg Meissner on 12.11.20.
//

import SwiftData
import SwiftUI

struct AppSidebarNavigation: View {
    @Environment(DeepLinkManager.self) var deepLinkManager
    @Environment(GrocyViewModel.self) private var grocyVM
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// The stock overview at first launch, which the detail shows without a selection too, so the sidebar marks it.
    @State private var selection: NavigationItem? = .stockOverview
    /// The selection of this window, kept when the system ends the app.
    @SceneStorage("sidebarSelection") private var storedSelection: String = NavigationItem.stockOverview.rawValue
    /// The screens pushed onto the selected place, so a deep link to the place that's already selected shows the place
    /// itself, not what was pushed on it.
    @State private var detailPath = NavigationPath()
    /// The search in the sidebar, across stock, products, recipes and master data. While it has text, the detail shows the results.
    @State private var searchText: String = ""

    @Query private var systemConfigList: [SystemConfig]

    var body: some View {
        NavigationSplitView(
            sidebar: {
                sidebar
                    // Only while the server can't be used, at the bottom of the sidebar, like Mail's offline status.
                    .serverStatusBar(isShown: grocyVM.connectionProblem != nil)
            },
            detail: {
                NavigationStack(path: $detailPath) {
                    if searchText.isEmpty {
                        Navigation(selection: $selection)
                    } else {
                        GlobalSearchView(searchText: $searchText)
                    }
                }
                #if os(iOS)
                    // Collapsed (iPhone), the sidebar isn't visible on the screens opened from it, so they show it too.
                    .serverStatusBar(isShown: grocyVM.connectionProblem != nil && horizontalSizeClass == .compact)
                #endif
            }
        )
        .searchable(text: $searchText, placement: .sidebar, prompt: "Products, recipes and more")
        .onChange(of: searchText.isEmpty) {
            // Results and the place have their own pages, so switching between them starts at the top.
            detailPath = NavigationPath()
        }
        .onAppear {
            if let restored = NavigationItem(rawValue: storedSelection) {
                selection = restored
            }
            openPendingDestination()
            openPendingQuickScan()
        }
        .onChange(of: selection) { _, newSelection in
            detailPath = NavigationPath()
            // Choosing a place ends the search, so the place shows.
            searchText = ""
            storedSelection = (newSelection ?? .stockOverview).rawValue
        }
        .onChange(of: deepLinkManager.pendingDestination) { _, _ in
            openPendingDestination()
        }
        .onChange(of: deepLinkManager.pendingQuickScan) { _, _ in
            openPendingQuickScan()
        }
    }

    private var sidebar: some View {
        #if os(iOS)
            // Read here, because the sidebar's own column can be compact on iPad too.
            Sidebar(selection: $selection, isCollapsed: horizontalSizeClass == .compact)
        #else
            Sidebar(selection: $selection)
        #endif
    }

    /// The Quick Scan control shows Quick Scan in place. The Mac has no Quick Scan, so the link is dropped there.
    private func openPendingQuickScan() {
        guard deepLinkManager.takeQuickScan() else { return }
        #if os(iOS)
            detailPath = NavigationPath()
            selection = .quickScan
        #endif
    }

    private func openPendingDestination() {
        guard let destination = deepLinkManager.takeDestination() else { return }
        // A place the server turned off isn't in the sidebar, so the link keeps the current place.
        guard destination.place.isEnabled(in: systemConfigList.first) else { return }
        detailPath = NavigationPath()
        selection = NavigationItem(destination)
    }
}

#Preview {
    AppSidebarNavigation()
}
