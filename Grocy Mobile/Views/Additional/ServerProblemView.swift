//
//  ServerProblemView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 02.03.21.
//

import SwiftUI

struct ServerProblemView: View {
    @Environment(GrocyViewModel.self) private var grocyVM
    /// Large illustration symbol that still follows the text size (Dynamic Type).
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 100

    @State private var isLoading: Bool = false
    @State private var showsFailedData: Bool = false
    #if os(iOS)
        @State private var showsLog: Bool = false
    #else
        @Environment(\.openWindow) private var openWindow
    #endif

    var isCompact: Bool = false

    private enum ServerErrorState: Identifiable {
        case connection, api, other, none

        var id: Int {
            self.hashValue
        }
    }
    private var serverErrorState: ServerErrorState {
        if grocyVM.failedToLoadErrors.isEmpty {
            return .none
        }
        for error in grocyVM.failedToLoadErrors {
            switch error {
            case APIError.decodingError:
                return .api
            case APIError.serverError:
                return .connection
            default:
                break
            }
        }
        return .other
    }

    private var serverErrorInfo: (String, LocalizedStringKey) {
        switch serverErrorState {
        case .connection:
            return (MySymbols.offline, "No connection to server.")
        case .api:
            return (MySymbols.api, "API error detected.")
        case .other:
            return (MySymbols.unknown, "Unknown error occured.")
        case .none:
            return (MySymbols.success, "")
        }
    }

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            await grocyVM.retryFailedRequests()
            isLoading = false
        }
    }

    var body: some View {
        if !isCompact {
            normalView
        } else {
            compactView
        }
    }

    var normalView: some View {
        VStack(alignment: .center, spacing: Spacing.xLarge) {
            Image(systemName: serverErrorInfo.0)
                .font(.system(size: symbolSize))
                .accessibilityHidden(true)
            if serverErrorState != .none {
                VStack(alignment: .center) {
                    Text(serverErrorInfo.1)
                    Text("Please check the log to determine the problem.")
                        .font(.caption)
                }
            }
            Button(
                action: {
                    reload()
                },
                label: {
                    Label("Try again", systemImage: MySymbols.reload)
                        .symbolEffect(.rotate, isActive: isLoading)
                        .frame(maxWidth: .infinity)
                }
            )
            // System glass style: handles pressed and disabled states and keeps the label legible.
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            if !failedDataNames.isEmpty {
                Button("Show failed data", systemImage: MySymbols.info) {
                    showsFailedData = true
                }
                .popover(isPresented: $showsFailedData) {
                    failedDataList
                }
            }
            // The text asks to check the log, so it's one tap away.
            showLogButton
        }
    }

    private var showLogButton: some View {
        Button("Show app log", systemImage: MySymbols.logFile) {
            #if os(iOS)
                showsLog = true
            #else
                openWindow(id: AppWindow.appLog)
            #endif
        }
        #if os(iOS)
            .sheet(isPresented: $showsLog) {
                NavigationStack {
                    LogView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(role: .close) {
                                    showsLog = false
                                }
                            }
                        }
                }
            }
        #endif
    }

    /// The API names of the data that failed to load, for a closer look at the problem.
    private var failedDataNames: [String] {
        (grocyVM.failedToLoadObjects.map(\.rawValue) + grocyVM.failedToLoadAdditionalObjects.map(\.rawValue)).sorted()
    }

    private var failedDataList: some View {
        NavigationStack {
            List(failedDataNames, id: \.self) { name in
                Text(name)
                    .monospaced()
            }
            .navigationTitle("Failed data")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .frame(minWidth: Sizes.failedDataListWidth, minHeight: Sizes.failedDataListHeight)
        .presentationDetents([.medium, .large])
    }

    var compactView: some View {
        HStack(alignment: .center) {
            Image(systemName: serverErrorInfo.0)
            VStack(alignment: .leading) {
                Text(serverErrorInfo.1)
                Text("Please check the log to determine the problem.")
                    .font(.caption)
            }
            Spacer()
            Button(
                action: {
                    reload()
                },
                label: {
                    Label("Try again", systemImage: MySymbols.reload)
                        .symbolEffect(.rotate, isActive: isLoading)
                }
            )
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(.horizontal)
        // Tinted background with primary text keeps the contrast above 4.5:1 in light and dark mode.
        .background(Color(.GrocyColors.grocyRedBackground), in: .rect(cornerRadius: 5))
    }
}

#Preview {
    ServerProblemView()
}

#Preview {
    ServerProblemView(isCompact: true)
}
