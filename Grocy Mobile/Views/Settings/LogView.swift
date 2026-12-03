//
//  LogView.swift
//  Grocy-SwiftUI
//
//  Created by Georg Meissner on 16.02.21.
//

import OSLog
import SwiftUI
import UniformTypeIdentifiers

struct LogView: View {
    @Environment(GrocyViewModel.self) private var grocyVM

    @AppStorage("localizationKey") var localizationKey: String = "en"

    @State private var exportLog: ExportLog = ExportLog(content: Data())
    @State private var isExporting: Bool = false
    @State private var isLoadingLog: Bool = false

    struct ExportLog: FileDocument {
        static var readableContentTypes: [UTType] { [.plainText] }

        var content: Data
        init(content: Data) {
            self.content = content
        }
        init(configuration: ReadConfiguration) throws {
            guard let data = configuration.file.regularFileContents
            else {
                throw CocoaError(.fileReadCorruptFile)
            }
            content = data
        }
        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            return FileWrapper(regularFileWithContents: content)
        }
    }

    func shareFile() {
        if let logData = grocyVM.logEntries.map({
            "\(formatDateAsString($0.date, showTime: true, localizationKey: localizationKey) ?? ""): \($0.composedMessage)"
        }).joined(separator: "\n").data(using: .utf8) {
            exportLog = ExportLog(content: logData)
            isExporting = true
        } else {
            print("Error exporting log")
        }
    }

    var body: some View {
        List {
            if isLoadingLog {
                ProgressView()
                    .progressViewStyle(.circular)
            }
            ForEach(grocyVM.logEntries.reversed(), id: \.logRowID) { logEntry in
                VStack(alignment: .leading) {
                    Text(formatDateAsString(logEntry.date, showTime: true, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                    Text(logEntry.composedMessage)
                }
            }
        }
        .overlay {
            if !isLoadingLog && grocyVM.logEntries.isEmpty {
                ContentUnavailableView("No log entry found.", systemImage: MySymbols.logFile)
            }
        }
        .navigationTitle("App log")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                #if os(macOS)
                    // A Mac list has no pull to refresh.
                    Button {
                        Task { await grocyVM.getLogEntries() }
                    } label: {
                        Label("Reload", systemImage: MySymbols.reload)
                            .macHelp("Reload")
                    }
                    .keyboardShortcut("r")
                #endif
                Button {
                    shareFile()
                } label: {
                    Label("Share", systemImage: MySymbols.share)
                        .macHelp("Share")
                }
            }
        }
        .task {
            isLoadingLog = true
            await grocyVM.getLogEntries()
            isLoadingLog = false
        }
        .refreshable {
            await grocyVM.getLogEntries()
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportLog,
            contentType: .plainText,
            defaultFilename: "Grocy-SwiftUI_LOG.log"
        ) { result in
            if case .success = result {
                print("Export successful.")
            } else {
                print("Export failed.")
            }
        }
    }
}

#Preview(traits: .previewData) {
    NavigationStack {
        LogView()
    }
}

extension OSLogEntryLog {
    /// The same for an entry after the log is read again (each read makes new objects), so rows aren't rebuilt.
    fileprivate var logRowID: String {
        "\(date.timeIntervalSince1970)-\(category)-\(composedMessage)"
    }
}
