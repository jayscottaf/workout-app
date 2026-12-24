import Foundation

// What the iPhone and the Apple Watch send each other.
// The iPhone keeps all the data. The Watch shows a copy (a "snapshot") and sends back what you do on it.

/// Everything the Watch needs to draw its screens.
struct WatchSnapshot: Codable, Equatable {
    /// The workout the phone would offer next. nil while one is in progress.
    var next: WatchNext?
    /// The workout in progress, if any.
    var active: WatchWorkout?
    /// The last workout finished today, if any.
    var summary: WatchSummary?
    /// Rest between sets chosen in Settings, in seconds. 0 means automatic.
    var restOverride: Int = 0
    /// The rest countdown, so the phone and the Watch show the same one.
    var rest: WatchRest? = nil
    /// Pounds or kilograms, as chosen on the phone (nil from an older iPhone app: pounds).
    var unit: WeightUnit? = nil
    var sentAt: Date = Date()
}

/// A rest countdown shared by the phone and the Watch. The newest change wins.
struct WatchRest: Codable, Equatable {
    /// nil when there is no countdown (skipped or never started).
    var endsAt: Date?
    var total: Double
    /// When it was last started, lengthened or skipped, on either device.
    var changedAt: Date
}

struct WatchNext: Codable, Equatable {
    var dayNumber: Int
    /// How many days the routine has (nil from an older iPhone app: three).
    var dayCount: Int?
    var title: String
    var exerciseCount: Int
    var minutes: Int
}

struct WatchWorkout: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var startedAt: Date
    /// false when the phone saved this workout to Apple Health and will replace that entry itself
    /// (it was finished, then reopened).
    var trackHealth: Bool = true
    /// The exercise showing on the phone and the Watch, so both stay on the same one.
    var currentEntryID: UUID? = nil
    /// When it was last carried on after Finish (Keep going on the phone), if it was.
    var reopenedAt: Date? = nil
    var entries: [WatchEntry]

    var doneSets: [WatchSet] { entries.flatMap { $0.sets.filter(\.done) } }
    var setsLeft: Int { entries.reduce(0) { $0 + $1.sets.filter { !$0.done }.count } }
    var firstOpenIndex: Int? { entries.firstIndex { !$0.isDone } }

    /// True when this is under way after that finish: a different workout, or the same one carried on since.
    /// False for an older copy sent before the phone heard about the finish.
    func isUnderWay(afterFinishing id: UUID, at end: Date) -> Bool {
        guard id == self.id else { return true }
        return reopenedAt.map { $0 > end } ?? false
    }
}

struct WatchEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var restSeconds: Int
    var increment: Double
    var isBodyweight: Bool
    /// The bar weight when this exercise is loaded with plates (0 for a plate-loaded machine), else nil.
    var bar: Double? = nil
    /// Where the weight stack's numbers begin (2.5 on a 2.5, 7.5, 12.5 … stack), else nil.
    var stackStart: Double? = nil
    var setup: String? = nil
    var timed: Bool? = nil
    var assisted: Bool? = nil
    var sets: [WatchSet]

    var nextSet: WatchSet? { sets.first { !$0.done } }
    var isDone: Bool { !sets.isEmpty && nextSet == nil }
}

struct WatchSet: Codable, Equatable, Identifiable {
    var id: UUID
    var index: Int
    var weight: Double
    var reps: Int
    var lastWeight: Double?
    var lastReps: Int?
    var done: Bool
    var isRecord: Bool = false
}

struct WatchSummary: Codable, Equatable {
    var workoutID: UUID
    var title: String
    var endedAt: Date
    var minutes: Int
    var sets: Int
    var records: Int
}

struct WatchSwapOption: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var isBestMatch: Bool
}

/// An exercise the Watch can add to the workout in progress.
struct WatchAddOption: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    /// Muscle group, for example "Abs".
    var group: String
}

/// What the Watch asks the iPhone to do.
enum WatchCommand: Codable, Equatable {
    case refresh
    case start(quick: Bool)
    case log(setID: UUID, weight: Double, reps: Int, at: Date)
    case finish(workoutID: UUID, at: Date, savedToHealth: Bool)
    case swapOptions(entryID: UUID)
    case swap(entryID: UUID, exerciseID: String)
    /// The Watch is recording heart rate for this workout and will save it to Apple Health itself.
    case tracking(workoutID: UUID)
    /// The Watch saved this workout to Apple Health.
    case healthSaved(workoutID: UUID)
    case healthFailed(workoutID: UUID)
    /// Move an exercise to the end of the workout (its machine is busy).
    case later(entryID: UUID)
    /// Change how far one step moves the weight for this exercise.
    case step(entryID: UUID, increment: Double)
    /// Ask which exercises can be added.
    case addOptions
    /// Add an exercise to the end of the workout.
    case add(exerciseID: String)
    /// The Watch moved to this exercise: show it on the phone too.
    case focus(entryID: UUID)
    /// The rest countdown was started, lengthened or skipped on the Watch.
    case rest(WatchRest)
}

/// Keys of the dictionaries sent over the phone-to-Watch connection.
struct WatchLog: Codable, Equatable {
    let workoutID: UUID
    let setID: UUID
    let weight: Double
    let reps: Int
    let at: Date
}

enum WatchWire {
    static let pending = "pendingLogs"
    static let accepted = "acceptedLogs"
    static let command = "cmd"
    static let snapshot = "snapshot"
    static let swaps = "swaps"
    static let record = "record"
    static let adds = "adds"

    static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, from data: Any?) -> T? {
        guard let data = data as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

extension WatchSnapshot {
    /// Move an exercise to the end, the same way the phone does it.
    mutating func moveToEnd(entryID: UUID) {
        guard var workout = active, let index = workout.entries.firstIndex(where: { $0.id == entryID }) else { return }
        workout.entries.append(workout.entries.remove(at: index))
        active = workout
    }

    mutating func setIncrement(entryID: UUID, _ value: Double) {
        guard var workout = active, let index = workout.entries.firstIndex(where: { $0.id == entryID }) else { return }
        workout.entries[index].increment = value
        active = workout
    }

    /// Mark a set as logged, the same way the phone does it. Returns false if the set is not there.
    @discardableResult
    mutating func markLogged(setID: UUID, weight: Double, reps: Int) -> Bool {
        guard var workout = active else { return false }
        for e in workout.entries.indices {
            guard let s = workout.entries[e].sets.firstIndex(where: { $0.id == setID }) else { continue }
            guard !workout.entries[e].sets[s].done else { return false }
            let changed = workout.entries[e].sets[s].weight != weight
            workout.entries[e].sets[s].weight = weight
            workout.entries[e].sets[s].reps = reps
            workout.entries[e].sets[s].done = true
            if changed {
                // A changed weight carries to the sets still to come.
                for later in workout.entries[e].sets.indices where later > s && !workout.entries[e].sets[later].done {
                    workout.entries[e].sets[later].weight = weight
                }
            }
            active = workout
            return true
        }
        return false
    }
}
