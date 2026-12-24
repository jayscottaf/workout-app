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
                             CustomExercise.self, CustomEquipment.self, ExercisePrefs.self, CardioRecord.self, SavedSettings.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// A new iPhone's untouched "My gym" goes once an older gym arrives, but never one you used.
    @MainActor
    private static func checkStarterGym() throws {
        struct Failure: Error { var step: String }
        let suite = "starterGymCheck"
        guard let defaults = UserDefaults(suiteName: suite) else { throw Failure(step: "defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }
        for used in [false, true] {
            let store = try container()
            let context = store.mainContext
            let starter = Store.makeGym(name: "My gym", typeIDs: ["dumbbells"], context: context)
            for item in starter.items { item.confirmed = false }
            // Read before the gym can be deleted.
            let assumed = starter.items.map { "assumed." + $0.id.uuidString }
            defer { assumed.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
            defaults.set(starter.id.uuidString, forKey: Store.starterGymKey)
            try context.save()
            Store.removeExtraStarterGym(context, defaults: defaults)
            guard try context.fetchCount(FetchDescriptor<Gym>()) == 1 else { throw Failure(step: "alone") }
            if used { context.insert(Workout(day: nil, isQuick: false, gymID: starter.id, gymName: starter.name)) }
            let older = Store.makeGym(name: "North", typeIDs: ["dumbbells"], context: context)
            older.createdAt = starter.createdAt.addingTimeInterval(-60)
            try context.save()
            Store.removeExtraStarterGym(context, defaults: defaults)
            guard try context.fetchCount(FetchDescriptor<Gym>()) == (used ? 2 : 1) else { throw Failure(step: "used \(used)") }
        }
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
        // Sets still to come follow the last weight logged, also after a set is corrected.
        let second = entry.sortedSets[1], third = entry.sortedSets[2]
        Store.reopen(first, context: context)
        first.weight = planned + 15
        Store.complete(first, in: entry, history: History([]), context: context)
        try check(second.weight == planned + 15 && third.weight == planned + 15)
        second.weight = planned + 30
        Store.complete(second, in: entry, history: History([]), context: context)
        try check(third.weight == planned + 30)
        Store.reopen(second, context: context)
        try check(third.weight == planned + 15)
        Store.reopen(first, context: context)
        first.weight = planned
        second.weight = planned
        Store.complete(first, in: entry, history: History([]), context: context)
        try check(second.weight == planned && third.weight == planned)
        // A better set takes the badge, and gives it back when it is un-checked.
        let past = Store.start(plan: [plan], day: day, quick: false, gym: gym, context: context,
                               startedAt: Date().addingTimeInterval(-86_400))
        guard let earlier = past.sortedEntries.first, earlier.historyKey == entry.historyKey else { throw Failure.check(#line) }
        earlier.sortedSets[0].weight = max(planned - 20, 5)
        earlier.sortedSets[0].reps = 1
        Store.complete(earlier.sortedSets[0], in: earlier, history: History([]), context: context)
        try check(Store.finish(past, context: context, at: Date().addingTimeInterval(-80_000)))
        let before = Store.history([past])
        Store.reopen(first, context: context)
        first.weight = planned + 15
        Store.complete(first, in: entry, history: before, context: context)
        try check(first.prKindRaw != nil)
        second.weight = planned + 30
        Store.complete(second, in: entry, history: before, context: context)
        try check(first.prKindRaw == nil && second.prKindRaw != nil)
        Store.reopen(second, context: context)
        try check(first.prKindRaw != nil && second.prKindRaw == nil)
        context.delete(past)
        Store.reopen(first, context: context)
        first.weight = planned
        second.weight = planned
        Store.complete(first, in: entry, history: History([]), context: context)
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
        // A note shares the row with the rest and changes no rep range.
        Store.setNote("  Elbows in ", for: press.id, context: context)
        let pressPrefs = try context.fetch(FetchDescriptor<ExercisePrefs>())
        try check(pressPrefs.count == 1 && Store.note(for: press.id, in: pressPrefs) == "Elbows in")
        try check(Store.rangeOverrides(pressPrefs).isEmpty)
        try checkStarterGym()
        // Upgrade a Build 29 file twice, simulating interruption after the first database save.
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let ride = CardioItem.entry(kind: .cycle, end: Date(), seconds: 1800,
                                          distance: "6.5", kilometers: false, calories: "200")
        else { throw Failure.check(#line) }
        let legacy = CardioJournal(timer: CardioTimer(kind: .walk, start: Date()), entries: [ride])
        for _ in 0..<2 {
            try legacy.save(to: url)
            let migrated = try CardioRecord.migrate(file: url, container: source)
            try check(migrated.entries == [ride] && migrated.timer == legacy.timer)
            try check(try CardioJournal.load(from: url).entries.isEmpty)
        }
        try check(try context.fetchCount(FetchDescriptor<CardioRecord>()) == 1)
        // A second row for the same exercise, as two iPhones can make before they sync, must not block backups.
        context.insert(ExercisePrefs(exerciseID: press.id, repLow: 6, repHigh: 9))
        try context.save()
        let backup = try WorkoutBackup(context: context)
        try check(backup.prefs.count == 1 && backup.prefs[0].low == 6 && backup.prefs[0].rest == 105 && backup.prefs[0].note == "Elbows in")
        let copy = try JSONDecoder().decode(WorkoutBackup.self, from: JSONEncoder().encode(backup))
        try check(copy.cardio == [ride])
        var old = copy
        old.version = 1
        old.cardio = nil
        old.cardioCounts = nil
        let decoded = try JSONDecoder().decode(WorkoutBackup.self, from: JSONEncoder().encode(old))
        let clean = try container()
        try decoded.restore(into: clean.mainContext, applySettings: false)
        try check(try CardioRecord.entries(in: clean.mainContext).isEmpty)
        try check(try copy.restoreCardio(into: clean.mainContext) == 1)
        try check(try copy.restoreCardio(into: clean.mainContext) == 0)
        try check(try clean.mainContext.fetchCount(FetchDescriptor<Workout>()) == 1)
        let destination = try container()
        let target = destination.mainContext
        var invalid = copy
        invalid.cardio?[0].local = false
        do {
            try invalid.restore(into: target, applySettings: false)
            throw Failure.check(#line)
        } catch WorkoutBackup.Problem.invalid {}
        try check(try CardioRecord.entries(in: target).isEmpty)
        invalid = copy
        invalid.workouts.append(copy.workouts[0])
        do {
            try invalid.restore(into: target, applySettings: false)
            throw Failure.check(#line)
        } catch WorkoutBackup.Problem.invalid {}
        try check(try target.fetchCount(FetchDescriptor<Workout>()) == 0)
        try copy.restore(into: target, applySettings: false)
        try check(try CardioRecord.entries(in: target) == [ride])
        try check(try copy.restoreCardio(into: target) == 0)
        let restored = try target.fetch(FetchDescriptor<Workout>()).first
        try check(restored?.id == workout.id && restored?.completedSets.count == 2)
        try check(restored?.sortedEntries.first?.historyKey == entry.historyKey)
        let equipment = try target.fetch(FetchDescriptor<Equipment>()).first(where: { $0.id == station.id })
        try check(equipment?.notes == station.notes && equipment?.stackStart == 2.5)
        try check(try target.fetch(FetchDescriptor<ExercisePrefs>()).first?.restSeconds == 105)
        try check(try target.fetch(FetchDescriptor<ExercisePrefs>()).first?.note == "Elbows in")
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

        // Add an unticked stack mid-workout. The first set must stay with the bench,
        // and a one-day swap must leave the routine slot on the original movement.
        guard let bench = ExerciseCatalog.exercise("back_ext"), let machine = bench.equipmentAlternative else {
            throw Failure.check(#line)
        }
        Store.setHas(bench.equipmentType, true, gym: gym, context: context)
        let back = DayType(title: "Back", exercises: [bench.id])
        let original = Planner.planExercise(bench, slotID: back.slotID(0), gym: gym.info, history: History([]))
        let active = Store.start(plan: [original], day: back, quick: false, gym: gym, context: context)
        guard let old = active.sortedEntries.first, let logged = old.nextSet else { throw Failure.check(#line) }
        let total = old.allSets.count
        logged.weight = 0
        logged.reps = 12
        Store.complete(logged, in: old, history: History([]), context: context)
        Store.setHas(machine.equipmentType, true, gym: gym, context: context)
        Store.swap(old, to: machine, in: active, gym: gym, history: History([]), overrides: [:], context: context)
        try check(active.sortedEntries.count == 2 && old.completedSets.map(\.id) == [logged.id])
        try check(old.slotID == back.slotID(0) && old.historyKey == bench.id && old.nextSet == nil)
        guard let stack = active.sortedEntries.last, let next = stack.nextSet,
              let added = gym.items.first(where: { $0.typeID == machine.equipment }) else { throw Failure.check(#line) }
        try check(stack.equipmentID == added.id && stack.slotID == nil && stack.allSets.count == total - 1)
        try check(stack.historyKey == HistoryKey.make(exerciseID: machine.id, equipment: added.info))
        next.weight = 40
        next.reps = 10
        Store.complete(next, in: stack, history: History([]), context: context)
        try check(Store.finish(active, context: context))
        try check(active.completedSets.count == 2 && logged.weight == 0 && logged.reps == 12 && next.weight == 40)

        // A recurring extra also needs to come back after a temporary switch made before set one.
        var prior = old.record
        prior.slotID = nil
        prior.isExtra = true
        let history = History([WorkoutRecord(date: Date(), day: day, gymID: gym.id, entries: [prior])])
        for remember in [false, true] {
            let plan = Planner.plan(day: day, includeAbs: false, quick: false, gym: gym.info, history: history)
            let visit = Store.start(plan: plan, day: day, quick: false, gym: gym, context: context)
            guard let extra = visit.sortedEntries.first(where: { $0.exerciseID == bench.id && $0.isExtra }) else {
                throw Failure.check(#line)
            }
            Store.swap(extra, to: machine, in: visit, gym: gym, history: history, overrides: [:],
                       context: context, remember: remember)
            guard let attempt = extra.nextSet else { throw Failure.check(#line) }
            Store.complete(attempt, in: extra, history: history, context: context)
            try check(Store.finish(visit, context: context))
            let followUp = History([visit.record] + history.workouts)
            try check(followUp.lastExtras(dayID: day.id, gymID: gym.id) == [remember ? machine.id : bench.id])
            try check(extra.exerciseID == machine.id && extra.historyKey == stack.historyKey)
        }

        // A Build 25 user could add an unlinked weight stack before this name was built in.
        let customGym = Store.makeGym(name: "Annex", typeIDs: [], context: context)
        let saved = Store.createMachine(name: "Back Extension Machine", kind: .stack, increment: 2.5,
                                        gym: customGym, context: context)
        defer { Store.loadCustom(target) }
        guard let savedStation = customGym.items.first else { throw Failure.check(#line) }
        savedStation.notes = "Seat 5"
        try check(saved.catalogID == machine.equipment)
        let matching = EquipmentDirectory.matching("back extension", group: .back, gym: customGym.info, onlyHere: true)
        try check(matching.map(\.id) == [machine.equipment])
        try check(Planner.isAvailable(machine, gym: customGym.info))
        Store.setHas(machine.equipmentType, true, gym: customGym, context: context)
        try check(customGym.items.count == 1)
        let onSaved = Planner.planExercise(machine, slotID: nil, gym: customGym.info, history: History([]))
        try check(onSaved.equipment?.id == savedStation.id && onSaved.increment == 2.5)
        Store.setHas(machine.equipmentType, false, gym: customGym, context: context)
        try check(!Planner.isAvailable(machine, gym: customGym.info))
        Store.setHas(machine.equipmentType, true, gym: customGym, context: context)
        try check(customGym.items.count == 1 && customGym.items.first?.id == savedStation.id && savedStation.notes == "Seat 5")
    }
}
#endif
