//
//  ChoreLogRowView.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 11.12.25.
//

import SwiftUI

struct ChoreLogRowView: View {
    var choreLogEntry: ChoreLogEntry
    var chore: Chore?
    var user: GrocyUser?
    /// The entry's userfields that are shown in tables.
    var userfields: [RowUserfieldValue] = []

    @AppStorage("localizationKey") var localizationKey: String = "en"

    var body: some View {
        VStack(alignment: .leading) {
            Text(chore?.choreName ?? "")
                .font(.headline)
                .italic(choreLogEntry.skipped)
                .foregroundStyle(!choreLogEntry.undone ? .primary : .secondary)
                .strikethrough(choreLogEntry.undone, color: .secondary)
            if isTrackedLate {
                // The red row background alone doesn't tell it.
                RowStatusLabel(title: Text("Tracked late"), systemImage: MySymbols.overdue)
            }
            if choreLogEntry.undone {
                HStack {
                    Text("\(Text("Undone on")):")
                    Spacer()
                    Text(formatDateTimeAsString(choreLogEntry.undoneTimestamp, localizationKey: localizationKey) ?? "")
                    Text(getRelativeDateAsText(choreLogEntry.undoneTimestamp, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                        .italic()
                }
            }
            if let trackedTime = choreLogEntry.trackedTime {
                HStack {
                    Text("\(Text("Tracked time")):")
                    Spacer()
                    Text(formatDateTimeAsString(trackedTime, dateOnly: chore?.trackDateOnly ?? false, localizationKey: localizationKey) ?? "")
                    Text(getRelativeDateAsText(trackedTime, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                        .italic()
                    if choreLogEntry.skipped {
                        Text("Skipped")
                            .italic()
                    }
                }
            }
            if let scheduledExecutionTime = choreLogEntry.scheduledExecutionTime {
                HStack {
                    Text("\(Text("Scheduled tracking time")):")
                    Spacer()
                    Text(formatDateTimeAsString(scheduledExecutionTime, dateOnly: chore?.trackDateOnly ?? false, localizationKey: localizationKey) ?? "")
                    Text(getRelativeDateAsText(scheduledExecutionTime, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                        .italic()
                }
            }
            if let user {
                HStack {
                    Text("\(Text("Done by")):")
                    Spacer()
                    Text(user.displayName)
                }
            }
            // When it was entered, only if that's not about the tracked time: a chore tracked afterwards for an
            // earlier time. The Mac table and Grocy web hide this column at first.
            if isTrackedAfterwards {
                HStack {
                    Text("\(Text("Time of tracking")):")
                    Spacer()
                    Text(formatDateTimeAsString(choreLogEntry.rowCreatedTimestamp, localizationKey: localizationKey) ?? "")
                    Text(getRelativeDateAsText(choreLogEntry.rowCreatedTimestamp, localizationKey: localizationKey) ?? "")
                        .font(.caption)
                        .italic()
                }
                .foregroundStyle(.secondary)
            }
            RowUserfieldsLine(values: userfields)
        }
        .statusRowBackground(isTrackedLate ? Color(.GrocyColors.grocyRedBackground) : nil)
    }

    /// Whether the entry was entered more than a minute after its tracked time (or before it).
    private var isTrackedAfterwards: Bool {
        guard let trackedTime = choreLogEntry.trackedTime else { return false }
        // A chore tracked "date only" has the day's start as its time, so only another day counts.
        if chore?.trackDateOnly ?? false {
            return !Calendar.current.isDate(trackedTime, inSameDayAs: choreLogEntry.rowCreatedTimestamp)
        }
        return abs(choreLogEntry.rowCreatedTimestamp.timeIntervalSince(trackedTime)) > 60
    }

    /// Like Grocy's journal: a chore that wasn't skipped and was tracked after its scheduled time.
    private var isTrackedLate: Bool {
        guard !choreLogEntry.skipped, let trackedTime = choreLogEntry.trackedTime, let scheduledExecutionTime = choreLogEntry.scheduledExecutionTime else {
            return false
        }
        return trackedTime > scheduledExecutionTime
    }
}

#Preview {
    List {
        ChoreLogRowView(
            choreLogEntry: ChoreLogEntry(trackedTime: Date(), scheduledExecutionTime: Date()),
            chore: Chore(choreName: "Chore"),
            user: GrocyUser(displayName: "User")
        )
    }
}
