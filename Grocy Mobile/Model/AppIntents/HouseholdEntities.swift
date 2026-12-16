//
//  HouseholdEntities.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 15.12.26.
//

import AppIntents
import Foundation
import SwiftData

// Chores, tasks and batteries, as Siri and Shortcuts see them. Each ID is the object's ID on the Grocy server (for a chore
// and a battery the chore's and battery's own ID, not the ID of its current state), so saved shortcuts keep working across
// launches and devices. Don't change the ID schemes: saved shortcuts store them.

// MARK: - Chore

struct ChoreEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Chore", numericFormat: "\(placeholder: .int) chores")
    static let defaultQuery = ChoreEntityQuery()

    let id: Int

    @Property(title: "Name")
    var name: String

    @Property(title: "Next due")
    var nextDue: Date?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: MySymbols.chores))
    }

    init(id: Int, name: String, nextDue: Date?) {
        self.id = id
        self.name = name
        self.nextDue = nextDue
    }

    init(_ chore: Chore) {
        self.init(id: chore.choreID, name: chore.choreName, nextDue: chore.nextEstimatedExecutionTime)
    }
}

/// Finds chores in the local cache; loads them once when nothing is cached yet.
struct ChoreEntityQuery: EntityStringQuery {
    @Dependency private var grocyVM: GrocyViewModel

    init() {}

    @MainActor
    func entities(for identifiers: [Int]) async throws -> [ChoreEntity] {
        try await allChores().filter { identifiers.contains($0.choreID) }.map { ChoreEntity($0) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ChoreEntity] {
        try await allChores().filter { $0.choreName.localizedStandardContains(string) }.map { ChoreEntity($0) }
    }

    /// The chores by due date, so the ones due first are suggested first.
    @MainActor
    func suggestedEntities() async throws -> [ChoreEntity] {
        try await allChores()
            .sorted { ($0.nextEstimatedExecutionTime ?? .distantFuture) < ($1.nextEstimatedExecutionTime ?? .distantFuture) }
            .map { ChoreEntity($0) }
    }

    @MainActor
    private func allChores() async throws -> [Chore] {
        let descriptor = FetchDescriptor<Chore>(sortBy: [SortDescriptor(\.choreName)])
        var chores = try grocyVM.modelContext.fetch(descriptor)
        if chores.isEmpty {
            await grocyVM.requestData(additionalObjects: [.chores])
            chores = try grocyVM.modelContext.fetch(descriptor)
        }
        return chores
    }
}

// MARK: - Task

struct TaskEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Task", numericFormat: "\(placeholder: .int) tasks")
    static let defaultQuery = TaskEntityQuery()

    let id: Int

    @Property(title: "Name")
    var name: String

    @Property(title: "Due date")
    var dueDate: Date?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: MySymbols.tasks))
    }

    init(id: Int, name: String, dueDate: Date?) {
        self.id = id
        self.name = name
        self.dueDate = dueDate
    }

    init(_ task: GrocyTask) {
        self.init(id: task.id, name: task.name, dueDate: task.dueDate)
    }
}

/// Finds the open tasks in the local cache. Done tasks are only found by their ID (for saved shortcuts).
struct TaskEntityQuery: EntityStringQuery {
    @Dependency private var grocyVM: GrocyViewModel

    init() {}

    @MainActor
    func entities(for identifiers: [Int]) async throws -> [TaskEntity] {
        try fetchTasks(predicate: #Predicate { identifiers.contains($0.id) }).map { TaskEntity($0) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [TaskEntity] {
        try await openTasks().filter { $0.name.localizedStandardContains(string) }.map { TaskEntity($0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [TaskEntity] {
        try await openTasks()
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
            .map { TaskEntity($0) }
    }

    @MainActor
    private func openTasks() async throws -> [GrocyTask] {
        let predicate = #Predicate<GrocyTask> { $0.done == false }
        var tasks = try fetchTasks(predicate: predicate)
        if tasks.isEmpty, try grocyVM.modelContext.fetchCount(FetchDescriptor<GrocyTask>()) == 0 {
            await grocyVM.requestData(objects: [.tasks])
            tasks = try fetchTasks(predicate: predicate)
        }
        return tasks
    }

    @MainActor
    private func fetchTasks(predicate: Predicate<GrocyTask>) throws -> [GrocyTask] {
        try grocyVM.modelContext.fetch(FetchDescriptor<GrocyTask>(predicate: predicate, sortBy: [SortDescriptor(\.name)]))
    }
}

// MARK: - Battery

struct BatteryEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Battery", numericFormat: "\(placeholder: .int) batteries")
    static let defaultQuery = BatteryEntityQuery()

    let id: Int

    @Property(title: "Name")
    var name: String

    @Property(title: "Next charge")
    var nextCharge: Date?

    /// Where the battery is used, shown as subtitle.
    let usedIn: String

    var displayRepresentation: DisplayRepresentation {
        if usedIn.isEmpty {
            return DisplayRepresentation(title: "\(name)", image: .init(systemName: MySymbols.batteries))
        }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(usedIn)", image: .init(systemName: MySymbols.batteries))
    }

    init(id: Int, name: String, usedIn: String, nextCharge: Date?) {
        self.id = id
        self.usedIn = usedIn
        self.name = name
        self.nextCharge = nextCharge
    }

    init(_ battery: Battery) {
        self.init(id: battery.batteryID, name: battery.batteryName, usedIn: battery.usedIn, nextCharge: battery.nextEstimatedChargeTime)
    }
}

/// Batteries are few, so the query lists them all.
struct BatteryEntityQuery: EnumerableEntityQuery {
    @Dependency private var grocyVM: GrocyViewModel

    init() {}

    @MainActor
    func allEntities() async throws -> [BatteryEntity] {
        let descriptor = FetchDescriptor<Battery>(sortBy: [SortDescriptor(\.batteryName)])
        var batteries = try grocyVM.modelContext.fetch(descriptor)
        if batteries.isEmpty {
            await grocyVM.requestData(additionalObjects: [.batteries])
            batteries = try grocyVM.modelContext.fetch(descriptor)
        }
        return batteries.map { BatteryEntity($0) }
    }

    @MainActor
    func entities(for identifiers: [Int]) async throws -> [BatteryEntity] {
        try await allEntities().filter { identifiers.contains($0.id) }
    }
}
