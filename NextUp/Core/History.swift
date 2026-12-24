import Foundation

// Plain snapshots of logged workouts. The app converts its saved data into these,
// and every rule (suggestions, rotation, streaks, records) reads only these.

struct SetRecord: Equatable {
    var weight: Double
    var reps: Int
    var isPR: Bool = false
    /// How the set felt, if you said (optional, press and hold a logged set).
    var effort: Effort? = nil
}

/// How a logged set felt. Optional: logging stays one tap.
enum Effort: String, CaseIterable, Codable {
    case easy, hard, failed

    var title: String {
        switch self {
        case .easy: return "Easy"
        case .hard: return "Hard"
        case .failed: return "Failed a rep"
        }
    }
}

/// Returning extras have no numbered routine slot. A temporary replacement can
/// carry the original exercise in its own slot without borrowing its history key.
enum ExtraSlot {
    private static let prefix = "extra:"
    static func id(for exerciseID: String) -> String { prefix + exerciseID }
    static func original(_ slot: String?) -> String? {
        guard let slot, slot.hasPrefix(prefix) else { return nil }
        return String(slot.dropFirst(prefix.count))
    }
}

struct EntryRecord {
    var exerciseID: String
    /// Which pile of history this belongs to. See `HistoryKey`.
    var historyKey: String
    var slotID: String?
    var sets: [SetRecord]
    /// Added by you on top of the routine (see `PlannedExercise.isExtra`).
    var isExtra = false
}

struct WorkoutRecord {
    var id: UUID = UUID()
    var date: Date
    var day: DayType?
    var gymID: UUID?
    var durationMinutes: Int = 0
    var entries: [EntryRecord]

    var isQuick = false

    var totalSets: Int { entries.reduce(0) { $0 + $1.sets.count } }
    var totalVolume: Double {
        entries.reduce(0) { sum, entry in
            let exercise = ExerciseCatalog.exercise(entry.exerciseID)
            guard exercise?.isAssisted != true, exercise?.isTimed != true else { return sum }
            return sum + entry.sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
        }
    }
    var prCount: Int { entries.reduce(0) { $0 + $1.sets.filter(\.isPR).count } }
    var includesAbs: Bool {
        entries.contains { !$0.sets.isEmpty && ExerciseCatalog.exercise($0.exerciseID)?.muscle == .abs }
    }
}

/// One past session of one exercise on one piece of equipment.
struct Session {
    var date: Date
    var sets: [SetRecord]

    var topWeight: Double { sets.map(\.weight).max() ?? 0 }
    var totalReps: Int { sets.reduce(0) { $0 + $1.reps } }
}

struct EquipmentInfo: Hashable {
    var id: UUID
    var typeID: String
    var name: String
    var increment: Double
    /// Where the weight stack's numbers begin (2.5 on a 2.5, 7.5, 12.5 … stack), 0 for most.
    var start: Double = 0

    var preferred = false
    var confirmed = true
    var type: EquipmentType? { EquipmentCatalog.type(typeID) }
}

struct GymInfo {
    var id: UUID
    var name: String
    var equipment: [EquipmentInfo]

    var typeIDs: Set<String> { Set(equipment.map(\.typeID)) }
}

enum HistoryKey {
    /// Machines get their own history per physical machine (weights on different machines
    /// are not comparable). Free weights and body weight share one history everywhere.
    static func make(exerciseID: String, equipment: EquipmentInfo?) -> String {
        if let equipment, equipment.type?.category == .machine {
            return "\(exerciseID)@\(equipment.id.uuidString)"
        }
        return exerciseID
    }
}

/// One weighted exercise in one finished workout, for the list on Progress.
struct LoggedLift {
    /// See `HistoryKey`.
    var key: String
    /// When its last set was logged.
    var lastSet: Date?

    /// Every key once, the most recently done first. `workouts` is newest first, each in its on-screen order.
    /// Goes by when sets were logged, because you may not follow the listed order; on a tie, listed later is newer.
    static func latestFirst(_ workouts: [[LoggedLift]]) -> [String] {
        var seen: Set<String> = []
        return workouts.flatMap { lifts in
            lifts.enumerated().sorted {
                let (a, b) = ($0.element.lastSet ?? .distantPast, $1.element.lastSet ?? .distantPast)
                return a != b ? a > b : $0.offset > $1.offset
            }
            .map(\.element.key)
        }
        .filter { seen.insert($0).inserted }
    }
}

struct History {
    /// Newest first.
    let workouts: [WorkoutRecord]

    init(_ workouts: [WorkoutRecord]) {
        self.workouts = workouts.sorted { $0.date > $1.date }
    }

    /// Past sessions for one history key, newest first.
    func sessions(for key: String) -> [Session] {
        var result: [Session] = []
        for workout in workouts {
            for entry in workout.entries where entry.historyKey == key && !entry.sets.isEmpty {
                result.append(Session(date: workout.date, sets: entry.sets))
            }
        }
        return result
    }

    /// Short days update performance without becoming a new template.
    func fullCount(for key: String, gymID: UUID?, routine: Bool) -> Int {
        for workout in workouts where !workout.isQuick && workout.gymID == gymID {
            if let last = workout.entries.first(where: { $0.historyKey == key && !$0.sets.isEmpty }) {
                return routine ? max(3, last.sets.count) : last.sets.count
            }
        }
        return 3
    }

    func hasHistory(_ key: String) -> Bool {
        workouts.contains { $0.entries.contains { $0.historyKey == key && !$0.sets.isEmpty } }
    }

    /// Every set ever logged under a key (for record checks).
    func allSets(for key: String) -> [SetRecord] {
        sessions(for: key).flatMap(\.sets)
    }

    /// The most recent rotation day that was trained.
    var lastDay: DayType? {
        workouts.first { $0.day != nil }?.day
    }

    var lastAbsDate: Date? {
        workouts.first { $0.includesAbs }?.date
    }

    /// When each muscle was last the main target of an exercise.
    func lastTrained() -> [Muscle: Date] {
        var result: [Muscle: Date] = [:]
        for workout in workouts {
            for entry in workout.entries where !entry.sets.isEmpty {
                guard let muscle = ExerciseCatalog.exercise(entry.exerciseID)?.muscle else { continue }
                if result[muscle] == nil { result[muscle] = workout.date }
            }
        }
        return result
    }

    /// Exercises you added and did the last time you did this day at this gym, in order.
    /// Not doing one (or removing it) that time means it stops coming back.
    func lastExtras(dayID: String, gymID: UUID?) -> [String] {
        guard let last = workouts.first(where: { !$0.isQuick && $0.day?.id == dayID && $0.gymID == gymID && $0.totalSets > 0 }) else { return [] }
        return last.entries.filter { $0.isExtra && !$0.sets.isEmpty }.map {
            ExtraSlot.original($0.slotID) ?? $0.exerciseID
        }
    }

    /// What was done most recently for a routine slot at a given gym (so a swap sticks per gym).
    func lastExercise(slotID: String, gymID: UUID?) -> String? {
        for workout in workouts where workout.gymID == gymID {
            if let entry = workout.entries.first(where: { $0.slotID == slotID && !$0.sets.isEmpty }) {
                return entry.exerciseID
            }
        }
        return nil
    }
}
