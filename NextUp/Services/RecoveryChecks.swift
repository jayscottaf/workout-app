#if DEBUG
import SwiftUI
import SwiftData

/// Exercise the real SwiftData models in isolated stores with no cloud entitlements or Health writes.
struct RecoveryChecks: View {
    @State private var result = "Checking"
    var body: some View {
        Text(result).task {
            do {
                try Self.run()
                result = "Recovery checks passed"
            } catch { result = "Recovery checks failed · \(error)" }
        }
    }

    private static func container() throws -> ModelContainer {
        let schema = Schema([Gym.self, Equipment.self, Workout.self, ExerciseEntry.self, SetEntry.self,
                             CustomExercise.self, CustomEquipment.self, ExercisePrefs.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    @MainActor
    private static func run() throws {
        enum Failure: Error { case check(Int) }
        func check(_ value: Bool, line: Int = #line) throws {
            guard value else { throw Failure.check(line) }
        }
        let source = try container()
        let context = source.mainContext
        guard let press = ExerciseCatalog.exercise("machine_chest_press") else { throw Failure.check(#line) }
        let gym = Store.makeGym(name: "North", typeIDs: [press.equipment], context: context)
        let station = Equipment(typeID: press.equipment, name: "Window", increment: 7.5)
        context.insert(station)
        station.gym = gym
        station.stackStart = 2.5
        station.notes = "Private seat marker"
        let day = DayType(title: "Press", exercises: [press.id])
        let plan = Planner.planExercise(press, slotID: day.slotID(0), gym: gym.info,
                                        history: History([]), station: station.info)
        let workout = Store.start(plan: [plan], day: day, quick: false, gym: gym, context: context,
                                  startedAt: Date().addingTimeInterval(-600))
        guard let entry = workout.sortedEntries.first, entry.sortedSets.count >= 3 else { throw Failure.check(#line) }
        try check(entry.equipmentID == station.id && entry.increment == 7.5)
        let first = entry.sortedSets[0]
        first.reps = entry.repHigh
        let later = entry.sortedSets[1]
        let planned = later.weight
        Store.complete(first, in: entry, history: History([]), context: context)
        try check(later.weight == planned)
        try check(Store.finish(workout, context: context))
        let log = WatchLog(workoutID: workout.id, setID: later.id, weight: 70, reps: 9,
                           at: Date().addingTimeInterval(-10))
        let encoded = WatchWire.encode([log])
        try check(WatchWire.decode([WatchLog].self, from: encoded) == [log])
        _ = Store.receiveWatchLog(setID: later.id, workoutID: UUID(), weight: 55, reps: 10, at: log.at, context: context)
        try check(workout.completedSets.count == 1)
        for value in [70.0, 80.0] {
            _ = Store.receiveWatchLog(setID: later.id, workoutID: log.workoutID, weight: value,
                                      reps: log.reps, at: log.at, context: context)
        }
        try check(Store.hasSavedSet(later.id, context: context) && workout.completedSets.count == 2 && later.weight == 70)
        try check(workout.endedAt != nil && workout.record.totalSets == 2)
        Store.setRest(105, for: [press.id], context: context)
        let backup = try WorkoutBackup(context: context)
        let copy = try JSONDecoder().decode(WorkoutBackup.self, from: JSONEncoder().encode(backup))
        let destination = try container()
        let target = destination.mainContext
        var invalid = copy
        invalid.workouts.append(copy.workouts[0])
        do {
            try invalid.restore(into: target, applySettings: false)
            throw Failure.check(#line)
        } catch WorkoutBackup.Problem.invalid {}
        try check(try target.fetchCount(FetchDescriptor<Workout>()) == 0)
        try copy.restore(into: target, applySettings: false)
        let restored = try target.fetch(FetchDescriptor<Workout>()).first
        try check(restored?.id == workout.id && restored?.completedSets.count == 2)
        try check(restored?.sortedEntries.first?.historyKey == entry.historyKey)
        let equipment = try target.fetch(FetchDescriptor<Equipment>()).first(where: { $0.id == station.id })
        try check(equipment?.notes == station.notes && equipment?.stackStart == 2.5)
        try check(try target.fetch(FetchDescriptor<ExercisePrefs>()).first?.restSeconds == 105)
        do {
            try copy.restore(into: target, applySettings: false)
            throw Failure.check(#line)
        } catch WorkoutBackup.Problem.existing {}
        let imported = ImportedWorkout(title: "Previously", start: Date().addingTimeInterval(-90000),
            end: Date().addingTimeInterval(-88800), exercises: [ImportedExercise(name: "Chest press machine",
                sets: [ImportedSet(weight: 55, reps: 9)])])
        let result = try Store.importWorkouts([imported, imported], source: .hevy, gymID: gym.id,
                                              stations: [press.equipment: station.id], context: target)
        try check(result.workouts == 1 && result.sets == 1 && result.skipped == 1)
        let previous = try target.fetch(FetchDescriptor<Workout>()).first(where: { $0.dayTitle == "Previously" })
        try check(previous?.sortedEntries.first?.equipmentID == station.id)
        let input = CoachBrief.input(for: workout, workouts: [workout], gyms: [gym], rangeOverrides: [:])
        let share = WorkoutShareText.make(workout, input: input)
        try check(!share.contains(station.notes) && !share.contains(gym.name) && !share.contains("Last time"))
    }
}
#endif
