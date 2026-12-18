import Foundation
import SwiftData

/// Completed training log entries created in Next Up. HealthKit imports never
/// enter this model. The UUID is shared across devices, backups and Health.
@Model
final class CardioRecord {
    var id: UUID = UUID()
    var start: Date = Date()
    var activity: String = ""
    var minutes: Double = 0
    var miles: Double?
    var calories: Int?

    private init(_ entry: CardioItem) {
        id = entry.id
        start = entry.date
        activity = entry.kind.rawValue
        minutes = entry.minutes
        miles = entry.miles
        calories = entry.calories
    }

    var item: CardioItem? {
        guard let kind = CardioKind(rawValue: activity) else { return nil }
        let entry = CardioItem(id: id, date: start, kind: kind, minutes: minutes,
                               miles: miles, calories: calories, local: true)
        return entry.validTrainingEntry ? entry : nil
    }

    static func entries(in context: ModelContext) throws -> [CardioItem] {
        let rows = try context.fetch(FetchDescriptor<CardioRecord>())
        return CardioItem.distinct(try rows.map {
            guard let item = $0.item else { throw WorkoutBackup.Problem.invalid }
            return item
        })
    }

    /// Stage only. The caller commits this along with the rest of the backup.
    @discardableResult
    static func stage(_ entries: [CardioItem], in context: ModelContext) throws -> Int {
        guard entries.allSatisfy(\.validTrainingEntry) else { throw WorkoutBackup.Problem.invalid }
        guard !entries.isEmpty else { return 0 }
        let existing = try Self.entries(in: context)
        let additions = CardioItem.distinct(entries).filter { entry in
            !existing.contains { $0.matches(entry) }
        }
        for entry in additions { context.insert(CardioRecord(entry)) }
        return additions.count
    }

    /// Keep the Build 29 file intact until the database save succeeds.
    /// Replaying the migration after an interrupted cleanup is safe.
    static func migrate(file: URL, container: ModelContainer) throws -> CardioJournal {
        var journal = try CardioJournal.load(from: file)
        let context = ModelContext(container)
        if !journal.entries.isEmpty {
            try stage(journal.entries, in: context)
            try context.save()
            journal.entries = []
            try journal.save(to: file)
        }
        journal.entries = try entries(in: context)
        return journal
    }
}
