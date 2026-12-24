import Foundation
import SwiftData

/// A portable snapshot of app-owned training data. Never serialize Health samples,
/// notification permissions, CloudKit identifiers, or the SwiftData store itself.
struct WorkoutBackup: Codable {
    var version = 2
    // Absent only in version 1. Never source this from HealthService's merged view.
    var cardio: [CardioItem]?
    var cardioCounts: Bool?
    var created = Date()
    var gyms: [Place]
    var workouts: [Training]
    var machines: [Machine]
    var exercises: [Move]
    var prefs: [Preference]
    var days: [DayType]
    var unit: WeightUnit
    var firstLoad: StartingLoad
    var currentGym: String
    var goal: Int
    var rest: Int
    var absDays: Int
    var keptPairs: String

    struct Place: Codable {
        var id: UUID, name: String, created: Date, stations: [Station]
    }
    struct Station: Codable {
        var id: UUID, type: String, name: String, step: Double, created: Date, notes: String
        var bar: Double?, start: Double?, disabled: Date?, preferred: Bool, confirmed: Bool
    }
    struct Machine: Codable {
        var id: String, name: String, kind: String, step: Double, retired: Bool, created: Date
    }
    struct Move: Codable {
        var id: String, name: String, muscle: String, equipment: String, low: Int, high: Int
        var compound: Bool, retired: Bool, created: Date
    }
    struct Preference: Codable {
        var id: String, low: Int, high: Int, rest: Int
        // Absent in backups made before exercise notes.
        var note: String?
    }
    struct Training: Codable {
        var id: UUID, start: Date, end: Date?, day: String?, title: String, quick: Bool
        var gymID: UUID?, gym: String, savedToHealth: Bool, entries: [Entry]
    }
    struct Entry: Codable {
        var id: UUID, exercise: String, order: Int, slot: String?, equipment: UUID?, name: String
        var key: String, low: Int, high: Int, step: Double, start: Double?, bar: Double?, rest: Int
        var explanation: String, kind: String, pair: UUID?, extra: Bool, sets: [Attempt]
    }
    struct Attempt: Codable {
        var id: UUID, index: Int, weight: Double, reps: Int, targetWeight: Double, targetReps: Int
        var lastWeight: Double?, lastReps: Int?, completed: Date?, record: String?, effort: String?
    }

    enum Problem: LocalizedError {
        case invalid, existing, unsaved
        var errorDescription: String? {
            switch self {
            case .invalid: return "This backup is incomplete or uses an unsupported format."
            case .existing: return "Restore needs an empty workout history and no custom exercises or edited gym setup. Your existing data is unchanged."
            case .unsaved: return "There are unsaved changes. Save them before continuing."
            }
        }
    }

    @MainActor
    init(context: ModelContext) throws {
        guard !context.hasChanges else { throw Problem.unsaved }
        let defaults = UserDefaults.standard
        cardio = try CardioRecord.entries(in: context)
        cardioCounts = defaults.object(forKey: CardioSetting.key) as? Bool ?? true
        days = RoutineStore.shared.days
        unit = Units.current
        firstLoad = StartingLoad.current
        goal = defaults.object(forKey: "weeklyGoal") as? Int ?? 3
        rest = defaults.integer(forKey: RestSetting.key)
        absDays = defaults.object(forKey: "absEveryDays") as? Int ?? 3
        keptPairs = defaults.string(forKey: "keptPairs") ?? ""
        currentGym = defaults.string(forKey: "currentGymID") ?? ""
        machines = try context.fetch(FetchDescriptor<CustomEquipment>()).map {
            Machine(id: $0.id, name: $0.name, kind: $0.kind.rawValue, step: $0.increment,
                    retired: $0.retired, created: $0.createdAt)
        }
        exercises = try context.fetch(FetchDescriptor<CustomExercise>()).map {
            Move(id: $0.id, name: $0.name, muscle: $0.muscleRaw, equipment: $0.equipmentID,
                 low: $0.repLow, high: $0.repHigh, compound: $0.compound, retired: $0.retired, created: $0.createdAt)
        }
        // Two iPhones can each have made a row for one exercise before they synced: keep one, with what either had.
        prefs = try Dictionary(grouping: context.fetch(FetchDescriptor<ExercisePrefs>()), by: \.exerciseID).map { id, rows in
            let range = rows.first { $0.repLow >= 1 && $0.repHigh > $0.repLow }
            return Preference(id: id, low: range?.repLow ?? 0, high: range?.repHigh ?? 0,
                              rest: rows.first { $0.restSeconds > 0 }?.restSeconds ?? 0, note: Store.note(for: id, in: rows))
        }
        gyms = try context.fetch(FetchDescriptor<Gym>(sortBy: [SortDescriptor(\.createdAt)])).map { gym in
            Place(id: gym.id, name: gym.name, created: gym.createdAt, stations: gym.allEquipment.map {
                Station(id: $0.id, type: $0.typeID, name: $0.name, step: $0.increment, created: $0.createdAt,
                        notes: $0.notes, bar: $0.barWeight, start: $0.stackStart, disabled: $0.disabledAt,
                        preferred: $0.preferred, confirmed: $0.confirmed)
            })
        }
        workouts = try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)])).map(Self.training)
        try validate()
    }

    private static func training(_ workout: Workout) -> Training {
        let entries = workout.allEntries.map { entry in
            let attempts = entry.sortedSets.map {
                Attempt(id: $0.id, index: $0.index, weight: $0.weight, reps: $0.reps, targetWeight: $0.targetWeight,
                        targetReps: $0.targetReps, lastWeight: $0.lastWeight, lastReps: $0.lastReps,
                        completed: $0.completedAt, record: $0.prKindRaw, effort: $0.effortRaw)
            }
            return Entry(id: entry.id, exercise: entry.exerciseID, order: entry.order, slot: entry.slotID,
                         equipment: entry.equipmentID, name: entry.equipmentName, key: entry.historyKey,
                         low: entry.repLow, high: entry.repHigh, step: entry.increment, start: entry.stackStart,
                         bar: entry.barWeight, rest: entry.restSeconds, explanation: entry.explanation,
                         kind: entry.kindRaw, pair: entry.supersetID, extra: entry.isExtra, sets: attempts)
        }
        return Training(id: workout.id, start: workout.startedAt, end: workout.endedAt, day: workout.dayRaw,
                        title: workout.dayTitle, quick: workout.isQuick, gymID: workout.gymID, gym: workout.gymName,
                        savedToHealth: workout.savedToHealth, entries: entries)
    }

    var setCount: Int {
        workouts.reduce(0) { count, w in
            count + w.entries.reduce(0) { $0 + $1.sets.filter { $0.completed != nil }.count }
        }
    }

    func validate() throws {
        func unique<T: Hashable>(_ ids: [T]) -> Bool { Set(ids).count == ids.count }
        func range(_ low: Int, _ high: Int) -> Bool { (1...86_400).contains(low) && (low...86_400).contains(high) }
        func load(_ n: Double?) -> Bool { (0...1_000_000).contains(n ?? 0) }
        func step(_ n: Double) -> Bool { (0.001...10000).contains(n) }
        func date(_ value: Date) -> Bool { abs(value.timeIntervalSince1970) < 10_000_000_000 }
        let stations = gyms.flatMap(\.stations)
        let entries = workouts.flatMap(\.entries)
        let sets = entries.flatMap(\.sets)
        let sessions = cardio ?? []
        guard (version == 1 && cardio == nil && cardioCounts == nil) ||
              (version == 2 && cardio != nil && cardioCounts != nil),
              unique(sessions.map(\.id)), sessions.allSatisfy(\.validTrainingEntry),
              date(created), !days.isEmpty, !gyms.isEmpty,
              (1...7).contains(goal), (0...86_400).contains(rest), (0...365).contains(absDays),
              unique(gyms.map(\.id)), unique(stations.map(\.id)), unique(days.map(\.id)),
              unique(workouts.map(\.id)), unique(entries.map(\.id)), unique(sets.map(\.id)),
              unique(exercises.map(\.id)), unique(machines.map(\.id)), unique(prefs.map(\.id)),
              workouts.filter({ $0.end == nil }).count <= 1,
              workouts.allSatisfy({ date($0.start) && date($0.end ?? $0.start) && ($0.end ?? $0.start) >= $0.start }),
              stations.allSatisfy({ step($0.step) && load($0.start) && load($0.bar) }),
              machines.allSatisfy({ $0.id.hasPrefix("custom-") && step($0.step) && CustomEquipment.Kind(rawValue: $0.kind) != nil }),
              exercises.allSatisfy({ $0.id.hasPrefix("custom-") && range($0.low, $0.high) && Muscle(rawValue: $0.muscle) != nil }),
              prefs.allSatisfy({ (($0.low == 0 && $0.high == 0) || range($0.low, $0.high)) && (0...86400).contains($0.rest) }),
              entries.allSatisfy({ range($0.low, $0.high) && step($0.step) && load($0.start) && load($0.bar)
                  && (0...86400).contains($0.rest) && (0...1_000_000).contains($0.order) }),
              sets.allSatisfy({ load($0.weight) && load($0.targetWeight) && load($0.lastWeight)
                  && (0...1_000_000).contains($0.index) && (1...86400).contains($0.reps)
                  && (1...86400).contains($0.targetReps) && (1...86400).contains($0.lastReps ?? 1)
                  && date($0.completed ?? created) }) else { throw Problem.invalid }
        for day in days {
            guard unique(day.items.map(\.key)), (day.quick ?? []).allSatisfy(day.items.indices.contains)
            else { throw Problem.invalid }
        }
    }

    @MainActor
    func restoreCardio(into destination: ModelContext) throws -> Int {
        try validate()
        guard !destination.hasChanges else { throw Problem.unsaved }
        let context = ModelContext(destination.container)
        context.autosaveEnabled = false
        let count = try CardioRecord.stage(cardio ?? [], in: context)
        try context.save()
        return count
    }

    @MainActor
    func restore(into destination: ModelContext, applySettings: Bool = true) throws {
        try validate()
        guard !destination.hasChanges else { throw Problem.unsaved }
        let context = ModelContext(destination.container)
        context.autosaveEnabled = false
        let existing = try context.fetch(FetchDescriptor<Gym>())
        guard try context.fetchCount(FetchDescriptor<Workout>()) == 0,
              try context.fetchCount(FetchDescriptor<CustomEquipment>()) == 0,
              try context.fetchCount(FetchDescriptor<CustomExercise>()) == 0,
              try context.fetchCount(FetchDescriptor<ExercisePrefs>()) == 0,
              existing.count <= 1, existing.allSatisfy({ gym in
                  gym.name == "My gym" && Set(gym.items.map(\.typeID)) == Set(EquipmentCatalog.commonIDs)
                    && gym.allEquipment.count == EquipmentCatalog.commonIDs.count
                    && gym.items.allSatisfy { !$0.confirmed && $0.notes.isEmpty && $0.disabledAt == nil }
              }) else { throw Problem.existing }
        for initial in existing { context.delete(initial) }
        for m in machines {
            guard let kind = CustomEquipment.Kind(rawValue: m.kind) else { throw Problem.invalid }
            let item = CustomEquipment(name: m.name, kind: kind, increment: m.step)
            item.id = m.id
            item.retired = m.retired
            item.createdAt = m.created
            context.insert(item)
        }
        for e in exercises {
            guard let muscle = Muscle(rawValue: e.muscle) else { throw Problem.invalid }
            let item = CustomExercise(name: e.name, muscle: muscle, equipmentID: e.equipment,
                                      repLow: e.low, repHigh: e.high, compound: e.compound)
            item.id = e.id
            item.createdAt = e.created
            item.retired = e.retired
            context.insert(item)
        }
        for p in prefs {
            context.insert(ExercisePrefs(exerciseID: p.id, repLow: p.low, repHigh: p.high, restSeconds: p.rest, note: p.note ?? ""))
        }
        var settings: [(Equipment, Station)] = []
        for g in gyms {
            let gym = Gym(name: g.name)
            gym.id = g.id
            gym.createdAt = g.created
            context.insert(gym)
            for s in g.stations {
                let item = Equipment(typeID: s.type, name: s.name, increment: s.step)
                item.id = s.id
                item.createdAt = s.created
                item.notes = s.notes
                item.barWeight = s.bar
                item.stackStart = s.start
                item.disabledAt = s.disabled
                context.insert(item)
                item.gym = gym
                settings.append((item, s))
            }
        }
        try CardioRecord.stage(cardio ?? [], in: context)
        for w in workouts { restore(w, context: context) }
        try context.save()
        guard applySettings else { return }
        let defaults = UserDefaults.standard
        for (item, s) in settings {
            item.confirmed = s.confirmed
            if s.preferred { defaults.set(s.id.uuidString, forKey: item.preferenceKey) }
        }
        if let cardioCounts { defaults.set(cardioCounts, forKey: CardioSetting.key) }
        defaults.set(currentGym, forKey: "currentGymID")
        defaults.set(goal, forKey: "weeklyGoal")
        defaults.set(rest, forKey: RestSetting.key)
        defaults.set(absDays, forKey: "absEveryDays")
        defaults.set(keptPairs, forKey: "keptPairs")
        defaults.set(firstLoad.rawValue, forKey: StartingLoad.key)
        Units.current = unit
        Store.loadCustom(context)
        RoutineStore.shared.days = days
        WatchLink.shared.push()
    }

    private func restore(_ w: Training, context: ModelContext) {
        let workout = Workout(day: nil, isQuick: w.quick, gymID: w.gymID, gymName: w.gym, startedAt: w.start)
        workout.id = w.id
        workout.dayRaw = w.day
        workout.dayTitle = w.title
        workout.endedAt = w.end
        workout.savedToHealth = w.savedToHealth
        context.insert(workout)
        for e in w.entries {
            let entry = ExerciseEntry(exerciseID: e.exercise, order: e.order)
            entry.id = e.id
            entry.slotID = e.slot
            entry.equipmentID = e.equipment
            entry.equipmentName = e.name
            entry.historyKey = e.key
            entry.repLow = e.low
            entry.repHigh = e.high
            entry.increment = e.step
            entry.stackStart = e.start
            entry.barWeight = e.bar
            entry.restSeconds = e.rest
            entry.explanation = e.explanation
            entry.kindRaw = e.kind
            entry.supersetID = e.pair
            entry.isExtra = e.extra
            context.insert(entry)
            entry.workout = workout
            for s in e.sets {
                let target = SetTarget(weight: s.targetWeight, reps: s.targetReps,
                                       lastWeight: s.lastWeight, lastReps: s.lastReps)
                let set = SetEntry(index: s.index, target: target)
                set.id = s.id
                set.weight = s.weight
                set.reps = s.reps
                set.completedAt = s.completed
                set.prKindRaw = s.record
                set.effortRaw = s.effort
                context.insert(set)
                set.entry = entry
            }
        }
    }
}
