import Foundation
import SwiftData

// What the app saves on the phone (SwiftData).

@Model
final class Gym {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date()
    /// Optional because iCloud sync requires it.
    @Relationship(deleteRule: .cascade, inverse: \Equipment.gym) var equipment: [Equipment]? = []
    var allEquipment: [Equipment] { equipment ?? [] }
    var items: [Equipment] { allEquipment.filter { $0.disabledAt == nil } }

    init(name: String) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
    }

    var sortedEquipment: [Equipment] { items.sorted { $0.createdAt < $1.createdAt } }

    var info: GymInfo {
        GymInfo(id: id, name: name, equipment: sortedEquipment.map(\.info))
    }
}

@Model
final class Equipment {
    var id: UUID = UUID()
    var typeID: String = ""
    var name: String = ""
    /// The real jump between weights on this piece of equipment, in pounds.
    var increment: Double = 5
    var createdAt: Date = Date()
    /// Your settings for this machine at this gym, like "Seat 4, back pad 2".
    var notes: String = ""
    /// What the bar weighs on this Smith machine, in pounds. nil means the usual 25 lb.
    var barWeight: Double?
    /// Where this weight stack's numbers begin, in pounds, when they are not multiples of the step
    /// (2.5 for a stack marked 2.5, 7.5, 12.5 …). nil means the usual 0.
    var stackStart: Double?
    /// Disabled equipment keeps its identity and settings. Existing records start enabled.
    var disabledAt: Date?
    var gym: Gym?

    init(typeID: String, name: String, increment: Double) {
        self.id = UUID()
        self.typeID = typeID
        self.name = name
        self.increment = increment
        self.createdAt = Date()
    }

    var type: EquipmentType? { EquipmentCatalog.type(typeID) }
    // Local choices never change the identifier used by SwiftData and CloudKit.
    var preferenceKey: String { "station.\(gym?.id.uuidString ?? "").\(typeID)" }
    var preferred: Bool { UserDefaults.standard.string(forKey: preferenceKey) == id.uuidString }
    var confirmed: Bool {
        get { !UserDefaults.standard.bool(forKey: "assumed." + id.uuidString) }
        set { UserDefaults.standard.set(!newValue, forKey: "assumed." + id.uuidString) }
    }
    var info: EquipmentInfo {
        EquipmentInfo(id: id, typeID: typeID, name: name, increment: increment, start: stackStart ?? 0,
                      preferred: preferred, confirmed: confirmed)
    }
    /// The bar on this Smith machine, in pounds: the one you set, else the usual 25 lb.
    var smithBar: Double { barWeight ?? Plates.smithBarWeight }
    /// Where this stack starts within one step (2.5 on a 2.5, 7.5, 12.5 … stack), 0 for the usual one.
    var stackOffset: Double { StackGrid.offset(step: increment, start: stackStart ?? 0) }
}

@Model
final class Workout {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    /// nil while the workout is still in progress.
    var endedAt: Date?
    var dayRaw: String?
    /// The day's name when the workout was started, so it still reads right after the routine changes.
    var dayTitle: String = ""
    var isQuick: Bool = false
    var gymID: UUID?
    var gymName: String = ""
    var savedToHealth: Bool = false
    /// Only ask to skip unfinished sets once during a session, including after Keep going.
    @Transient var confirmedSkips: Set<UUID> = []

    var unconfirmedSets: [SetEntry] {
        allEntries.flatMap(\.allSets).filter { $0.completedAt == nil && !confirmedSkips.contains($0.id) }
    }
    /// Optional because iCloud sync requires it; read it through `allEntries`.
    @Relationship(deleteRule: .cascade, inverse: \ExerciseEntry.workout) var entries: [ExerciseEntry]? = []
    var allEntries: [ExerciseEntry] { entries ?? [] }

    init(day: DayType?, isQuick: Bool, gymID: UUID?, gymName: String, startedAt: Date = Date()) {
        self.id = UUID()
        self.startedAt = startedAt
        self.dayRaw = day?.rawValue
        self.dayTitle = day?.title ?? ""
        self.isQuick = isQuick
        self.gymID = gymID
        self.gymName = gymName
    }

    var day: DayType? { dayRaw.map { Routine.day($0) ?? DayType(id: $0, title: dayTitle, exercises: []) } }
    var title: String {
        if !dayTitle.isEmpty { return dayTitle }
        if let title = day?.title, !title.isEmpty { return title }
        return "Workout"
    }
    var sortedEntries: [ExerciseEntry] {
        // Keep unfinished set IDs for late Watch messages. Only show completed work in history.
        let visible = endedAt == nil ? allEntries : allEntries.filter { !$0.completedSets.isEmpty }
        return visible.sorted { $0.order < $1.order }
    }

    /// The other exercise in `entry`'s superset, if it is in one.
    func partner(of entry: ExerciseEntry) -> ExerciseEntry? {
        guard let group = entry.supersetID else { return nil }
        return sortedEntries.first { $0.id != entry.id && $0.supersetID == group }
    }
    var completedSets: [SetEntry] { allEntries.flatMap(\.completedSets) }
    var durationMinutes: Int { Int(((endedAt ?? Date()).timeIntervalSince(startedAt) / 60).rounded()) }
    var totalVolume: Double { record.totalVolume }
    var prSets: [SetEntry] { completedSets.filter { $0.prKindRaw != nil } }

    /// "Next: Bench press · 135 lb × 8", for the Lock Screen card: the next set of `entry`, else of the first unfinished exercise.
    func nextUpText(after entry: ExerciseEntry?) -> String {
        let upcoming = entry.flatMap { e in e.nextSet.map { (e, $0) } }
            ?? sortedEntries.first { !$0.isDone }.flatMap { other in other.nextSet.map { (other, $0) } }
        guard let (nextEntry, set) = upcoming else { return "" }
        let amount = SetCount.amount(weight: set.weight, count: set.reps, timed: nextEntry.isTimed)
        return "Next: \(nextEntry.name) · \(amount)"
    }

    /// Snapshot for the rules engine (completed sets only).
    var record: WorkoutRecord {
        WorkoutRecord(id: id, date: startedAt, day: day, gymID: gymID, durationMinutes: durationMinutes,
                      entries: sortedEntries.map(\.record), isQuick: isQuick)
    }
}

@Model
final class ExerciseEntry {
    var id: UUID = UUID()
    var exerciseID: String = ""
    var order: Int = 0
    var slotID: String?
    var equipmentID: UUID?
    var equipmentName: String = ""
    var historyKey: String = ""
    var repLow: Int = 8
    var repHigh: Int = 12
    var increment: Double = 5
    /// Where today's weight stack starts (2.5 on a 2.5, 7.5, 12.5 … stack), in pounds. nil means 0.
    var stackStart: Double?
    /// What the bar weighs on the Smith machine used today, in pounds, when it is not the usual one.
    var barWeight: Double?
    var restSeconds: Int = 90
    /// Plain-language reason for today's targets.
    var explanation: String = ""
    var kindRaw: String = ""
    /// Exercises with the same id are a superset: you alternate their sets and rest after each round.
    var supersetID: UUID?
    /// Added by you on top of the routine; comes back next time on this day at this gym if you did it.
    var isExtra: Bool = false
    /// Optional because iCloud sync requires it; read it through `allSets`.
    @Relationship(deleteRule: .cascade, inverse: \SetEntry.entry) var sets: [SetEntry]? = []
    var allSets: [SetEntry] { sets ?? [] }
    var workout: Workout?

    init(exerciseID: String, order: Int) {
        self.id = UUID()
        self.exerciseID = exerciseID
        self.order = order
    }

    var exercise: ExerciseDef? { ExerciseCatalog.exercise(exerciseID) }
    var name: String { exercise?.name ?? exerciseID }
    var range: ClosedRange<Int> { repLow...max(repLow, repHigh) }
    var isBodyweight: Bool { exercise?.isBodyweight ?? false }
    /// A hold like the plank: each set's reps are seconds.
    var isTimed: Bool { exercise?.isTimed ?? false }
    /// The bar weight when this exercise is loaded with plates (0 for a plate-loaded machine), else nil.
    var plateBar: Double? {
        guard let exercise else { return nil }
        if let bar = Plates.bar(forEquipment: exercise.equipment) {
            return exercise.equipment == "smith" ? (barWeight ?? bar) : bar
        }
        // A plate-loaded machine you added yourself.
        return exercise.equipment.hasPrefix(CustomEquipment.prefix) && exercise.equipmentType.loading == CustomEquipment.plateLoading ? 0 : nil
    }
    /// Where today's stack starts, 0 when it is the usual 5, 10, 15.
    var start: Double { stackStart ?? 0 }
    /// One step lighter or heavier, landing on the stack's real weights.
    func lighter(_ weight: Double) -> Double { StackGrid.down(weight, step: increment, start: start) }
    func heavier(_ weight: Double) -> Double { StackGrid.up(weight, step: increment, start: start) }
    var sortedSets: [SetEntry] { allSets.sorted { $0.index < $1.index } }
    var completedSets: [SetEntry] { sortedSets.filter { $0.completedAt != nil } }
    var nextSet: SetEntry? { sortedSets.first { $0.completedAt == nil } }
    var isDone: Bool { !allSets.isEmpty && nextSet == nil }

    var record: EntryRecord {
        EntryRecord(exerciseID: exerciseID, historyKey: historyKey, slotID: slotID,
                    sets: completedSets.map { SetRecord(weight: $0.weight, reps: $0.reps, isPR: $0.prKindRaw != nil, effort: $0.effort) },
                    isExtra: isExtra)
    }
}

@Model
final class SetEntry {
    var id: UUID = UUID()
    var index: Int = 0
    var weight: Double = 0
    var reps: Int = 0
    var targetWeight: Double = 0
    var targetReps: Int = 0
    var lastWeight: Double?
    var lastReps: Int?
    var completedAt: Date?
    var prKindRaw: String?
    /// "easy", "hard" or "failed" when you said how the set felt.
    var effortRaw: String?
    var entry: ExerciseEntry?
    /// Seconds, not reps (a plank).
    var isTimed: Bool { entry?.isTimed ?? false }

    init(index: Int, target: SetTarget) {
        self.id = UUID()
        self.index = index
        self.weight = target.weight
        self.reps = target.reps
        self.targetWeight = target.weight
        self.targetReps = target.reps
        self.lastWeight = target.lastWeight
        self.lastReps = target.lastReps
    }

    var target: SetTarget { SetTarget(weight: targetWeight, reps: targetReps, lastWeight: lastWeight, lastReps: lastReps) }
    var prKind: PRKind? { prKindRaw.flatMap { PRKind(rawValue: $0) } }
    var effort: Effort? {
        get { effortRaw.flatMap { Effort(rawValue: $0) } }
        set { effortRaw = newValue?.rawValue }
    }

    /// Did this set beat the same set last time?
    var beatLastTime: Bool {
        guard let lastWeight, let lastReps else { return false }
        if entry?.exercise?.isAssisted == true {
            return weight <= lastWeight && reps >= lastReps && (weight < lastWeight || reps > lastReps)
        }
        return weight > lastWeight || (weight == lastWeight && reps > lastReps)
    }
}

/// Your own rep range for an exercise, when you change it from the default.
@Model
final class ExercisePrefs {
    var exerciseID: String = ""
    var repLow: Int = 8
    var repHigh: Int = 12
    /// The rest countdown you chose for this exercise from the rest timer, in seconds. 0 means none: use the default.
    /// A row made only for this has repLow 0, so it changes no rep range.
    var restSeconds: Int = 0
    /// Your own note for this exercise at any gym, like "Elbows in, pause at the bottom".
    var note: String = ""

    init(exerciseID: String, repLow: Int, repHigh: Int, restSeconds: Int = 0, note: String = "") {
        self.exerciseID = exerciseID
        self.repLow = repLow
        self.repHigh = repHigh
        self.restSeconds = restSeconds
        self.note = note
    }
}

/// Your routine and training settings, in one row, so they follow you to a new iPhone. See SettingsSync.
@Model
final class SavedSettings {
    var id: UUID = UUID()
    /// The oldest row is the shared one if two iPhones each made their own before they first synced.
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// A TrainingSettings as JSON.
    var data: Data?

    init(data: Data) {
        self.id = UUID()
        self.createdAt = Date()
        self.updatedAt = Date()
        self.data = data
    }
}

/// A kind of machine you added yourself (one that is not on the built-in list).
@Model
final class CustomEquipment {
    static let prefix = "custom-"
    static let plateLoading = "Plate-loaded"

    var id: String = ""
    var name: String = ""
    var plateLoaded: Bool = false
    /// "stack", "plates" or "bodyweight". Empty on machines made before body weight was an option.
    var kindRaw: String = ""
    var increment: Double = 5
    /// Removed by you: no longer offered, but old workouts still show its name.
    var retired: Bool = false
    var createdAt: Date = Date()

    enum Kind: String, CaseIterable {
        case stack, plates, bodyweight

        var title: String {
            switch self {
            case .stack: return "Weight stack (pin)"
            case .plates: return "Plates you load on it"
            case .bodyweight: return "Body weight (hold a plate if you like)"
            }
        }
    }

    var kind: Kind { Kind(rawValue: kindRaw) ?? (plateLoaded ? .plates : .stack) }

    init(name: String, kind: Kind, increment: Double) {
        self.id = CustomEquipment.prefix + UUID().uuidString
        self.name = name
        self.kindRaw = kind.rawValue
        self.plateLoaded = kind == .plates
        self.increment = increment
        self.createdAt = Date()
    }

    var type: EquipmentType {
        switch kind {
        case .bodyweight:
            return EquipmentType(id: id, name: name, category: .bodyweight, defaultIncrement: increment,
                                 loading: "Body weight · hold a plate for more")
        case .plates:
            return EquipmentType(id: id, name: name, category: .machine, defaultIncrement: increment, loading: CustomEquipment.plateLoading)
        case .stack:
            return EquipmentType(id: id, name: name, category: .machine, defaultIncrement: increment, loading: "Weight stack")
        }
    }
}

/// An exercise you made yourself. It behaves like a built-in one.
@Model
final class CustomExercise {
    var id: String = ""
    var name: String = ""
    var muscleRaw: String = ""
    /// EquipmentType id (built-in or one of your own machines).
    var equipmentID: String = ""
    var repLow: Int = 10
    var repHigh: Int = 15
    var compound: Bool = false
    var retired: Bool = false
    var createdAt: Date = Date()

    init(name: String, muscle: Muscle, equipmentID: String, repLow: Int, repHigh: Int, compound: Bool) {
        self.id = "custom-" + UUID().uuidString
        self.name = name
        self.muscleRaw = muscle.rawValue
        self.equipmentID = equipmentID
        self.repLow = repLow
        self.repHigh = repHigh
        self.compound = compound
        self.createdAt = Date()
    }

    var def: ExerciseDef {
        // Its own pattern per muscle: swaps offer it alongside the other exercises for that muscle.
        ExerciseDef(id: id, name: name, muscle: Muscle(rawValue: muscleRaw) ?? .chest, secondary: [], equipment: equipmentID,
                    pattern: "custom.\(muscleRaw)", repLow: repLow, repHigh: max(repLow + 1, repHigh), compound: compound,
                    starterWeight: ExerciseCatalog.starterWeight(equipment: equipmentID))
    }
}
