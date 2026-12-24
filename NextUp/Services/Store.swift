import Foundation
import SwiftData

// Glue between saved data (SwiftData models) and the rules engine in Core/.

enum Store {

    // MARK: reading

    static func finished(_ workouts: [Workout]) -> [Workout] {
        workouts.filter { $0.endedAt != nil }
    }

    static func history(_ workouts: [Workout]) -> History {
        History(finished(workouts).map(\.record))
    }

    static func rangeOverrides(_ prefs: [ExercisePrefs]) -> [String: ClosedRange<Int>] {
        var result: [String: ClosedRange<Int>] = [:]
        for pref in prefs where pref.repLow >= 1 && pref.repHigh > pref.repLow {
            result[pref.exerciseID] = pref.repLow...pref.repHigh
        }
        return result
    }

    /// Remember a rest length for these exercises, chosen with Set rest on the timer. 0 goes back to the usual rest.
    static func setRest(_ seconds: Int, for exerciseIDs: [String], context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<ExercisePrefs>())) ?? []
        for id in Set(exerciseIDs) {
            if let existing = all.first(where: { $0.exerciseID == id }) {
                existing.restSeconds = max(0, seconds)
            } else if seconds > 0 {
                // repLow 0: this row sets only the rest, not a rep range.
                context.insert(ExercisePrefs(exerciseID: id, repLow: 0, repHigh: 0, restSeconds: seconds))
            }
        }
        context.saveOrReport()
    }

    static func note(for exerciseID: String, in prefs: [ExercisePrefs]) -> String {
        prefs.first { $0.exerciseID == exerciseID && !$0.note.isEmpty }?.note ?? ""
    }

    static func setNote(_ text: String, for exerciseID: String, context: ModelContext) {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = ((try? context.fetch(FetchDescriptor<ExercisePrefs>())) ?? []).filter { $0.exerciseID == exerciseID }
        // Two iPhones can each have made a row before they synced, so clear them all.
        for row in rows { row.note = "" }
        if let row = rows.first {
            row.note = note
        } else if !note.isEmpty {
            // repLow 0: this row sets only the note, not a rep range.
            context.insert(ExercisePrefs(exerciseID: exerciseID, repLow: 0, repHigh: 0, note: note))
        }
        context.saveOrReport()
    }

    // MARK: starting and editing a workout

    @discardableResult
    static func start(plan: [PlannedExercise], day: DayType?, quick: Bool, gym: Gym?, context: ModelContext,
                      startedAt: Date = Date()) -> Workout {
        let workout = Workout(day: day, isQuick: quick, gymID: gym?.id, gymName: gym?.name ?? "", startedAt: startedAt)
        context.insert(workout)
        for (order, planned) in plan.enumerated() {
            addEntry(planned, order: order, to: workout, context: context)
        }
        context.saveOrReport()
        Usage.count(.workoutStarted(quick: quick))
        return workout
    }

    @discardableResult
    static func addEntry(_ planned: PlannedExercise, order: Int, to workout: Workout, context: ModelContext) -> ExerciseEntry {
        let entry = ExerciseEntry(exerciseID: planned.exercise.id, order: order)
        context.insert(entry)
        entry.workout = workout
        configure(entry, with: planned, context: context)
        return entry
    }

    /// Fill in (or re-fill) an entry from a plan: equipment, history key, range and fresh sets.
    private static func configure(_ entry: ExerciseEntry, with planned: PlannedExercise, context: ModelContext) {
        entry.exerciseID = planned.exercise.id
        entry.slotID = planned.slotID
        entry.isExtra = planned.isExtra
        entry.equipmentID = planned.equipment?.id
        entry.equipmentName = planned.equipment?.name ?? planned.exercise.equipmentType.name
        entry.historyKey = planned.historyKey
        entry.repLow = planned.range.lowerBound
        entry.repHigh = planned.range.upperBound
        entry.increment = planned.increment
        entry.stackStart = planned.start > 0 ? planned.start : nil
        entry.barWeight = nil
        if let id = planned.equipment?.id {
            let machine = (try? context.fetch(FetchDescriptor<Equipment>(predicate: #Predicate { $0.id == id })))?.first
            entry.barWeight = machine?.barWeight
        }
        entry.restSeconds = planned.restSeconds
        entry.explanation = planned.suggestion.explanation
        entry.kindRaw = planned.suggestion.kind.rawValue
        for (index, target) in planned.suggestion.targets.enumerated() {
            let set = SetEntry(index: index, target: target)
            context.insert(set)
            set.entry = entry
        }
    }

    /// Add an extra exercise to the end of a workout in progress.
    static func add(_ exercise: ExerciseDef, to workout: Workout, gym: Gym?, history: History,
                    overrides: [String: ClosedRange<Int>], context: ModelContext) {
        var planned = Planner.planExercise(exercise, slotID: nil, gym: gym?.info, history: history,
                                           rangeOverrides: overrides, quick: workout.isQuick)
        planned.isExtra = true
        let order = (workout.allEntries.map(\.order).max() ?? -1) + 1
        addEntry(planned, order: order, to: workout, context: context)
        context.saveOrReport()
    }

    /// A temporary substitution has no routine slot. Its sets still count toward performance. Sets already logged stay; the rest of the exercise is replaced.
    static func swap(_ entry: ExerciseEntry, to exercise: ExerciseDef, in workout: Workout, gym: Gym?, history: History,
                     overrides: [String: ClosedRange<Int>], context: ModelContext,
                     remember: Bool = false, station: EquipmentInfo? = nil) {
        let slot = remember && !entry.isExtra ? entry.slotID : nil
        var planned = Planner.planExercise(exercise, slotID: slot, gym: gym?.info, history: history,
                                           rangeOverrides: overrides, quick: workout.isQuick, station: station)
        let count = entry.allSets.count
        for set in entry.allSets.filter({ $0.completedAt == nil }) {
            entry.sets?.removeAll { $0.id == set.id }
            context.delete(set)
        }
        if entry.completedSets.isEmpty {
            planned.isExtra = remember && entry.isExtra
            if !remember, entry.isExtra, let day = workout.dayRaw {
                let original = ExtraSlot.original(entry.slotID) ?? entry.exerciseID
                if history.lastExtras(dayID: day, gymID: workout.gymID).contains(original) {
                    planned.slotID = ExtraSlot.id(for: original)
                    planned.isExtra = true
                }
            }
            configure(entry, with: planned, context: context)
        } else {
            // Keep what was logged on the old exercise, and continue on the new one right after it.
            let remaining = max(1, count - entry.completedSets.count)
            planned.suggestion.targets = Array(planned.suggestion.targets.prefix(remaining))
            planned.isExtra = remember && entry.isExtra
            if remember {
                entry.slotID = nil
                entry.isExtra = false
            }
            for other in workout.allEntries where other.order > entry.order { other.order += 1 }
            addEntry(planned, order: entry.order + 1, to: workout, context: context)
        }
        context.saveOrReport()
    }

    /// Take an exercise out of a workout in progress, with any sets logged on it.
    /// Only this workout changes: the saved routine keeps the exercise.
    static func remove(_ entry: ExerciseEntry, from workout: Workout, context: ModelContext) {
        if let group = entry.supersetID {
            for other in workout.allEntries where other.supersetID == group { other.supersetID = nil }
        }
        workout.entries?.removeAll { $0.id == entry.id }
        context.delete(entry)
        for (order, other) in workout.sortedEntries.enumerated() { other.order = order }
        context.saveOrReport()
    }

    /// "Do it later": move an exercise to the end of the workout, for when its machine is busy.
    /// Pair two exercises as a superset: `partner` moves to right after `entry`, and their sets alternate.
    static func superset(_ entry: ExerciseEntry, with partner: ExerciseEntry, in workout: Workout, context: ModelContext) {
        for other in workout.allEntries where other.supersetID != nil &&
            (other.supersetID == entry.supersetID || other.supersetID == partner.supersetID) {
            other.supersetID = nil
        }
        let group = UUID()
        entry.supersetID = group
        partner.supersetID = group
        var ordered = workout.sortedEntries.filter { $0.id != partner.id }
        let at = (ordered.firstIndex { $0.id == entry.id } ?? ordered.count - 1) + 1
        ordered.insert(partner, at: at)
        for (order, item) in ordered.enumerated() { item.order = order }
        context.saveOrReport()
    }

    /// Back to separate exercises.
    static func endSuperset(_ entry: ExerciseEntry, in workout: Workout, context: ModelContext) {
        guard let group = entry.supersetID else { return }
        for other in workout.allEntries where other.supersetID == group { other.supersetID = nil }
        context.saveOrReport()
    }

    static func moveToEnd(_ entry: ExerciseEntry, in workout: Workout, context: ModelContext) {
        let others = workout.sortedEntries.filter { $0.id != entry.id }
        for (order, other) in others.enumerated() { other.order = order }
        entry.order = others.count
        context.saveOrReport()
    }

    /// Pounds or kilograms. Saved weights stay as they are; every weight step moves to the new
    /// unit's grid (5 lb becomes 2.5 kg and back) so suggestions land on weights you can load.
    static func switchUnit(to unit: WeightUnit, context: ModelContext) {
        let old = Units.current
        guard old != unit else { return }
        Units.current = unit
        moveSteps(from: old, to: unit, by: Units.convertStep, context: context)
    }

    /// Settings from another iPhone brought its unit, but this iPhone's gyms, or the other's, may still have the
    /// old unit's steps. Those move; steps already on the new grid stay.
    static func moveStraySteps(from old: WeightUnit, to unit: WeightUnit, context: ModelContext) {
        guard old != unit else { return }
        moveSteps(from: old, to: unit, by: Units.convertStrayStep, context: context)
    }

    private static func moveSteps(from old: WeightUnit, to unit: WeightUnit,
                                  by convert: (Double, WeightUnit, WeightUnit) -> Double, context: ModelContext) {
        for equipment in (try? context.fetch(FetchDescriptor<Equipment>())) ?? [] {
            equipment.increment = convert(equipment.increment, old, unit)
            if let start = equipment.stackStart { equipment.stackStart = convert(start, old, unit) }
        }
        for machine in (try? context.fetch(FetchDescriptor<CustomEquipment>())) ?? [] {
            machine.increment = convert(machine.increment, old, unit)
        }
        let open = (try? context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil }))) ?? []
        for entry in open.flatMap(\.allEntries) {
            entry.increment = convert(entry.increment, old, unit)
            if let start = entry.stackStart { entry.stackStart = convert(start, old, unit) }
        }
        context.saveOrReport()
        loadCustom(context)
    }

    /// Change how far one step moves the weight for this exercise. The gym's equipment remembers it for next time.
    static func setIncrement(_ value: Double, for entry: ExerciseEntry, gym: Gym?, context: ModelContext) {
        guard value > 0 else { return }
        entry.increment = value
        if let id = entry.equipmentID, let equipment = gym?.allEquipment.first(where: { $0.id == id }) {
            equipment.increment = value
        }
        context.saveOrReport()
    }

    /// Where this weight stack's numbers begin (2.5 for a 2.5, 7.5, 12.5 … stack; 0 for the usual 5, 10, 15).
    /// The gym's equipment remembers it for next time. Today's sets still to come move onto the stack's real weights.
    static func setStackStart(_ value: Double, for entry: ExerciseEntry, gym: Gym?, context: ModelContext) {
        let start: Double? = value > 0 ? value : nil
        entry.stackStart = start
        if let id = entry.equipmentID, let equipment = gym?.allEquipment.first(where: { $0.id == id }) {
            equipment.stackStart = start
        }
        for set in entry.allSets where set.completedAt == nil && set.weight > 0 {
            set.weight = Progression.roundTo(set.weight, entry.increment, start: value)
        }
        context.saveOrReport()
    }

    /// What the Smith machine's bar weighs, in pounds. The gym's Smith machine remembers it for next time.
    static func setBarWeight(_ value: Double, for entry: ExerciseEntry, gym: Gym?, context: ModelContext) {
        guard value >= 0 else { return }
        entry.barWeight = value
        if let id = entry.equipmentID, let equipment = gym?.allEquipment.first(where: { $0.id == id }) {
            equipment.barWeight = value
        }
        context.saveOrReport()
    }

    /// Turn a kind of equipment on or off without changing the identity of any piece.
    static func setHas(_ type: EquipmentType, _ has: Bool, gym: Gym, context: ModelContext) {
        let matches = gym.allEquipment.filter { $0.info.matches(type.id) }
        if has { matches.forEach { $0.confirmed = true } }
        if has, matches.isEmpty {
            let item = Equipment(typeID: type.id, name: type.name, increment: type.step)
            context.insert(item)
            item.gym = gym
        } else {
            let disabledAt = has ? nil : Date()
            for item in matches where (item.disabledAt == nil) != has {
                item.disabledAt = disabledAt
            }
        }
        context.saveOrReport()
    }

    // MARK: your own exercises and machines

    /// Reads the exercises and machines you made into the catalog. Run at launch and after every change.
    static func loadCustom(_ context: ModelContext) {
        let machines = (try? context.fetch(FetchDescriptor<CustomEquipment>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        EquipmentCatalog.custom = machines.filter { !$0.retired }.map(\.type)
        EquipmentCatalog.retired = machines.filter(\.retired).map(\.type)
        let exercises = (try? context.fetch(FetchDescriptor<CustomExercise>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        ExerciseCatalog.custom = exercises.filter { !$0.retired }.map(\.def)
        ExerciseCatalog.retired = exercises.filter(\.retired).map(\.def)
    }

    /// A new kind of machine. If you are at a gym, it is added there straight away.
    @discardableResult
    static func createMachine(name: String, kind: CustomEquipment.Kind, increment: Double, gym: Gym?, context: ModelContext) -> EquipmentType {
        let machine = CustomEquipment(name: name, kind: kind, increment: increment)
        context.insert(machine)
        context.saveOrReport()
        loadCustom(context)
        if let gym { setHas(machine.type, true, gym: gym, context: context) }
        return machine.type
    }

    /// A new exercise. If you are at a gym that is not marked as having what it uses, that gets ticked too.
    @discardableResult
    static func createExercise(name: String, muscle: Muscle, equipmentID: String, compound: Bool, repLow: Int, repHigh: Int,
                               gym: Gym?, context: ModelContext) -> ExerciseDef {
        let exercise = CustomExercise(name: name, muscle: muscle, equipmentID: equipmentID, repLow: repLow, repHigh: repHigh,
                                      compound: compound)
        context.insert(exercise)
        context.saveOrReport()
        loadCustom(context)
        if let gym, equipmentID != EquipmentCatalog.bodyweightID, let type = EquipmentCatalog.type(equipmentID),
           !gym.items.contains(where: { $0.info.matches(equipmentID) }) {
            setHas(type, true, gym: gym, context: context)
        }
        return exercise.def
    }

    /// Built-in exercises that look like one you made: same muscle group, and every word of one name is in the other
    /// ("Preacher curl" matches "EZ-bar preacher curl" and "Preacher curl machine"). Closest first, at most three.
    static func builtInMatches(for exercise: CustomExercise) -> [ExerciseDef] {
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .map { $0.hasSuffix("s") && $0.count > 3 ? String($0.dropLast()) : $0 })
        }
        let mine = words(exercise.name)
        guard !mine.isEmpty else { return [] }
        let group = exercise.def.muscle.group
        return ExerciseCatalog.builtIn
            .filter { $0.muscle.group == group }
            .compactMap { candidate -> (Int, ExerciseDef)? in
                let theirs = words(candidate.name)
                guard mine.isSubset(of: theirs) || theirs.isSubset(of: mine) else { return nil }
                // The everyday exercises first, then the rest of the library.
                return (theirs.symmetricDifference(mine).count + (ExerciseCatalog.moreIDs.contains(candidate.id) ? 100 : 0), candidate)
            }
            .sorted { $0.0 < $1.0 }
            .prefix(3)
            .map(\.1)
    }

    /// Use the built-in exercise instead of one you made: sets you logged move over to it, your routine
    /// days switch to it, and gyms that had your machine get the built-in equipment instead.
    static func replace(_ exercise: CustomExercise, with builtIn: ExerciseDef, context: ModelContext) {
        let oldID = exercise.id
        let newID = builtIn.id
        let entries = (try? context.fetch(FetchDescriptor<ExerciseEntry>(predicate: #Predicate { $0.exerciseID == oldID }))) ?? []
        for entry in entries {
            entry.exerciseID = newID
            entry.historyKey = HistoryKey.make(exerciseID: newID, equipment: nil)
            entry.equipmentID = nil
            entry.equipmentName = builtIn.equipmentType.name
        }
        for prefs in (try? context.fetch(FetchDescriptor<ExercisePrefs>(predicate: #Predicate { $0.exerciseID == oldID }))) ?? [] {
            prefs.exerciseID = newID
        }

        // Gyms that have your machine get the built-in equipment, and your machine goes if nothing else uses it.
        let machineID = exercise.equipmentID
        if machineID.hasPrefix(CustomEquipment.prefix) {
            for item in (try? context.fetch(FetchDescriptor<Equipment>(predicate: #Predicate { $0.typeID == machineID }))) ?? [] {
                if let gym = item.gym, !gym.items.contains(where: { $0.typeID == builtIn.equipment }) {
                    setHas(builtIn.equipmentType, true, gym: gym, context: context)
                }
            }
            let others = ((try? context.fetch(FetchDescriptor<CustomExercise>())) ?? [])
                .filter { $0.id != oldID && !$0.retired && $0.equipmentID == machineID }
            if others.isEmpty,
               let machine = ((try? context.fetch(FetchDescriptor<CustomEquipment>())) ?? []).first(where: { $0.id == machineID }) {
                retire(machine, context: context)
            }
        }

        exercise.retired = true
        context.saveOrReport()
        loadCustom(context)
        Task { @MainActor in
            RoutineStore.shared.days = RoutineStore.shared.days.map { day in
                var day = day
                for index in day.items.indices where day.items[index].exercise == oldID {
                    day.items[index].exercise = newID
                }
                return day
            }
        }
    }

    static func retire(_ exercise: CustomExercise, context: ModelContext) {
        exercise.retired = true
        context.saveOrReport()
        loadCustom(context)
    }

    /// Removes the machine from every gym. Workouts already logged on it are kept.
    static func retire(_ machine: CustomEquipment, context: ModelContext) {
        machine.retired = true
        let id = machine.id
        for item in (try? context.fetch(FetchDescriptor<Equipment>(predicate: #Predicate { $0.typeID == id }))) ?? [] {
            context.delete(item)
        }
        context.saveOrReport()
        loadCustom(context)
    }

    static func addSet(to entry: ExerciseEntry, context: ModelContext) {
        let last = entry.sortedSets.last
        let target = SetTarget(weight: last?.weight ?? 0, reps: last?.reps ?? entry.repLow, lastWeight: nil, lastReps: nil)
        let set = SetEntry(index: (last?.index ?? -1) + 1, target: target)
        context.insert(set)
        set.entry = entry
        context.saveOrReport()
    }

    /// Take one set out of a workout in progress. An exercise always keeps one: remove the exercise instead.
    static func removeSet(_ set: SetEntry, from entry: ExerciseEntry, context: ModelContext) {
        guard entry.allSets.count > 1 else { return }
        // Opening it first gives its record badge and the weights it set back to the sets that stay.
        if set.completedAt != nil { reopen(set, context: context) }
        remove(set, from: entry, context: context)
    }

    // MARK: logging

    /// Confirm a set. Returns the kind of personal record it set, if any.
    @discardableResult
    static func complete(_ set: SetEntry, in entry: ExerciseEntry, history: History, context: ModelContext,
                         at date: Date = Date()) -> PRKind? {
        let previous = entry.completedSets.last { $0.index < set.index }?.weight
        set.completedAt = date
        updateBadges(entry, history: history)
        // Carry manual adjustments only. A top set earns an optional step, never a forced increase.
        for next in entry.sortedSets where next.completedAt == nil && next.index > set.index {
            if let weight = Progression.weightToCarry(logged: set.weight, planned: set.targetWeight, previous: previous,
                                                      next: next.weight, nextPlanned: next.targetWeight) {
                next.weight = weight
            }
        }
        if let id = entry.equipmentID {
            UserDefaults.standard.removeObject(forKey: "assumed." + id.uuidString)
        }
        context.saveOrReport()
        return set.prKindRaw.flatMap(PRKind.init(rawValue:))
    }

    /// Only compare against earlier sessions plus today's earlier sets, and only once there is a past to beat.
    /// One badge per exercise: a better set takes it from an earlier one, and gives it back when it is un-checked.
    private static func updateBadges(_ entry: ExerciseEntry, history: History) {
        let done = entry.completedSets
        let kinds = Stats.entryKinds(done.map { SetRecord(weight: $0.weight, reps: $0.reps) },
                                     past: history.allSets(for: entry.historyKey),
                                     assisted: entry.exercise?.isAssisted == true, timed: entry.isTimed,
                                     bodyweight: entry.isBodyweight)
        for (item, found) in zip(done, kinds) where item.prKindRaw != found?.rawValue {
            item.prKindRaw = found?.rawValue
        }
    }

    static func hasSavedSet(_ id: UUID, context: ModelContext) -> Bool {
        guard !context.hasChanges,
              let set = try? context.fetch(FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == id })).first
        else { return false }
        return set.completedAt != nil
    }

    /// Look up the original UUID even after phone Finish. Never recreate deleted sets.
    static func receiveWatchLog(setID: UUID, workoutID: UUID? = nil, weight: Double, reps: Int,
                                at date: Date, context: ModelContext) -> String? {
        guard weight.isFinite, weight >= 0, weight <= 100_000, (1...86_400).contains(reps),
              let set = try? context.fetch(FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == setID })).first,
              set.completedAt == nil, let entry = set.entry, let workout = entry.workout,
              workoutID == nil || workout.id == workoutID else { return nil }
        let prior = ((try? context.fetch(FetchDescriptor<Workout>())) ?? [])
            .filter { $0.startedAt < workout.startedAt }
        set.weight = weight
        set.reps = reps
        let kind = complete(set, in: entry, history: history(prior), context: context, at: date)
        if workout.endedAt != nil { recountRecords(context: context) }
        return kind?.text(weight: weight, reps: reps)
    }

    static func reopen(_ set: SetEntry, context: ModelContext) {
        set.entry?.workout?.confirmedSkips.remove(set.id)
        // Later sets that only followed the logged ones go back to what the sets still logged leave them at.
        // One you set yourself stays.
        let sets = set.entry?.sortedSets ?? []
        for next in sets where next.completedAt == nil && next.index > set.index {
            func following(_ logged: [SetEntry]) -> Double {
                Progression.weightFollowing(logged.map { (weight: $0.weight, planned: $0.targetWeight) }, planned: next.targetWeight)
            }
            let logged = sets.filter { $0.completedAt != nil && $0.index < next.index }
            if next.weight == following(logged) { next.weight = following(logged.filter { $0.id != set.id }) }
        }
        let hadBadge = set.prKindRaw != nil
        set.completedAt = nil
        set.prKindRaw = nil
        if hadBadge, let entry = set.entry, let workout = entry.workout {
            let prior = ((try? context.fetch(FetchDescriptor<Workout>())) ?? []).filter { $0.startedAt < workout.startedAt }
            updateBadges(entry, history: history(prior))
        }
        context.saveOrReport()
    }

    /// Return true only after a nonempty workout has been committed.
    @discardableResult
    static func finish(_ workout: Workout, context: ModelContext, at date: Date = Date()) -> Bool {
        guard !workout.completedSets.isEmpty else {
            context.delete(workout)
            context.saveOrReport()
            Usage.count(.workoutDiscarded)
            return false
        }
        // A paired Watch may still have logs in transit. Preserve their original UUIDs.
        // The finished-workout projection filters out any unlogged sets.
        let skipped = workout.allEntries.flatMap(\.allSets).filter { $0.completedAt == nil }.map(\.id)
        workout.endedAt = date
        guard context.saveOrReport() else {
            workout.endedAt = nil
            return false
        }
        workout.confirmedSkips = Set(skipped)
        Usage.count(.workoutFinished(sets: workout.completedSets.count,
                                     minutes: Int(date.timeIntervalSince(workout.startedAt) / 60)))
        return true
    }

    /// Workouts started today can be reopened after Finish to add exercises or sets.
    static func canReopen(_ workout: Workout, now: Date = Date()) -> Bool {
        workout.endedAt != nil && Calendar.current.isDate(workout.startedAt, inSameDayAs: now)
    }

    /// Put a finished workout back in progress. Finishing again saves it (and replaces its Health entry).
    @MainActor static func reopen(_ workout: Workout, context: ModelContext) {
        workout.confirmedSkips = Set(workout.allEntries.flatMap(\.allSets).filter { $0.completedAt == nil }.map(\.id))
        WatchLink.shared.willReopen(workout)
        workout.endedAt = nil
        context.saveOrReport()
    }

    // MARK: fixing a past workout

    /// Remove one logged set. An exercise left with no sets goes too.
    static func remove(_ set: SetEntry, from entry: ExerciseEntry, context: ModelContext) {
        entry.sets?.removeAll { $0.id == set.id }
        context.delete(set)
        if entry.allSets.isEmpty {
            entry.workout?.entries?.removeAll { $0.id == entry.id }
            context.delete(entry)
        } else {
            for (index, remaining) in entry.sortedSets.enumerated() { remaining.index = index }
        }
        context.saveOrReport()
    }

    /// Work out again which sets are personal records, across every finished workout.
    /// Called after a past workout was edited, because that can change records in later ones.
    static func recountRecords(context: ModelContext, save: Bool = true) {
        let all = (try? context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []
        let done = finished(all)
        let entries = done.map(\.sortedEntries)
        let kinds = Stats.recordKinds(entries.map { list in
            list.map { entry in
                Stats.RecordInput(historyKey: entry.historyKey,
                                  sets: entry.completedSets.map { SetRecord(weight: $0.weight, reps: $0.reps) },
                                  assisted: entry.exercise?.isAssisted == true, timed: entry.isTimed,
                                  bodyweight: entry.isBodyweight)
            }
        })
        for (w, list) in entries.enumerated() {
            for (e, entry) in list.enumerated() {
                for (s, set) in entry.completedSets.enumerated() {
                    let raw = kinds[w][e][s]?.rawValue
                    if set.prKindRaw != raw { set.prKindRaw = raw }
                }
            }
        }
        if save { context.saveOrReport() }
    }

    /// Workouts logged before the stricter record rule keep their old badges until this runs, once.
    static func applyRecordRule(context: ModelContext, defaults: UserDefaults = .standard) {
        let key = "recordRule", current = 2
        guard defaults.integer(forKey: key) < current,
              let count = try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil })),
              count > 0 else { return }
        recountRecords(context: context)
        if !context.hasChanges { defaults.set(current, forKey: key) }
    }

    // MARK: plain-language summary

    /// Share the same machine, rep overrides and workout history across both summaries.
    static func summaryPlans(_ workout: Workout, workouts: [Workout], gym: GymInfo?,
                             rangeOverrides: [String: ClosedRange<Int>]) -> [PlannedExercise] {
        // A calendar entry describes the next target as of that workout, using no later sessions.
        let previous = finished(workouts).filter { $0.startedAt < workout.startedAt }
        let history = History([workout.record] + previous.map(\.record))
        return workout.sortedEntries.compactMap { entry -> PlannedExercise? in
            guard !entry.completedSets.isEmpty, let exercise = entry.exercise,
                  !ExerciseCatalog.isRetired(exercise.id), Planner.isAvailable(exercise, gym: gym, history: history) else { return nil }
            let station = gym?.equipment.first { $0.id == entry.equipmentID }
            let plan = Planner.planExercise(exercise, slotID: entry.slotID, gym: gym, history: history,
                                            rangeOverrides: rangeOverrides, now: workout.endedAt ?? workout.startedAt, station: station)
            // Another machine (or one that no longer exists) cannot use this session's history.
            return plan.historyKey == entry.historyKey ? plan : nil
        }
    }

    static func summaryText(_ workout: Workout, workouts: [Workout], gym: GymInfo?,
                            rangeOverrides: [String: ClosedRange<Int>]) -> String {
        let sets = workout.completedSets
        var parts: [String] = []
        let comparable = sets.filter { $0.lastReps != nil }
        if comparable.isEmpty {
            parts.append("First time logging these, so today set your starting point. Next time each set gets a target to beat.")
        } else {
            let beat = comparable.filter(\.beatLastTime).count
            parts.append("You beat last time on \(beat) of \(comparable.count) set\(comparable.count == 1 ? "" : "s").")
        }
        let plans = summaryPlans(workout, workouts: workouts, gym: gym, rangeOverrides: rangeOverrides)
        let increase = plans.first { $0.suggestion.kind == .increase }
        let other = plans.first { $0.suggestion.kind != .increase }
        for plan in [increase, other].compactMap({ $0 }) {
            guard let target = plan.suggestion.targets.first else { continue }
            let exercise = plan.exercise
            let amount = exercise.isAssisted
                ? "\(target.reps) reps with \(Fmt.lb(target.weight)) of assistance"
                : SetCount.amount(weight: target.weight, count: target.reps, timed: exercise.isTimed)
            parts.append("Next time, start \(exercise.name) at \(amount).")
        }
        return parts.joined(separator: " ")
    }

    // MARK: first launch

    /// Make sure there is at least one gym so the app works straight away.
    static func seedIfNeeded(_ context: ModelContext, demo: Bool) {
        guard let existing = try? context.fetchCount(FetchDescriptor<Gym>()) else { return }
        guard existing == 0 else { return }
        if demo {
            DemoData.seed(context)
        } else {
            let gym = makeGym(name: "My gym", typeIDs: EquipmentCatalog.commonIDs, context: context)
            for item in gym.items { item.confirmed = false }
            UserDefaults.standard.set(gym.id.uuidString, forKey: starterGymKey)
        }
        context.saveOrReport()
    }

    static let starterGymKey = "starterGymID"

    static func convertStarterGym(from old: WeightUnit, to unit: WeightUnit, context: ModelContext) {
        guard let id = UserDefaults.standard.string(forKey: starterGymKey).flatMap(UUID.init(uuidString:)),
              let starter = (try? context.fetch(FetchDescriptor<Gym>()))?.first(where: { $0.id == id }) else { return }
        for item in starter.allEquipment {
            item.increment = Units.convertStep(item.increment, from: old, to: unit)
            if let start = item.stackStart { item.stackStart = Units.convertStep(start, from: old, to: unit) }
        }
        context.saveOrReport()
    }

    /// A new iPhone makes its own "My gym" before iCloud has brought yours. Once an older gym is here,
    /// that untouched starter gym goes. Anything you did with it (a workout, a setting, a new name) keeps it.
    static func removeExtraStarterGym(_ context: ModelContext, defaults: UserDefaults = .standard) {
        guard let id = defaults.string(forKey: starterGymKey).flatMap(UUID.init(uuidString:)),
              let gyms = try? context.fetch(FetchDescriptor<Gym>()),
              let starter = gyms.first(where: { $0.id == id }),
              gyms.contains(where: { $0.id != id && $0.createdAt < starter.createdAt }),
              starter.name == "My gym",
              starter.allEquipment.allSatisfy({ !$0.confirmed && $0.notes.isEmpty && $0.disabledAt == nil
                  && $0.stackStart == nil && $0.barWeight == nil }) else { return }
        let gymID: UUID? = id
        guard let used = try? context.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.gymID == gymID })), used == 0
        else { return }
        if defaults.string(forKey: "currentGymID") == id.uuidString { defaults.removeObject(forKey: "currentGymID") }
        defaults.removeObject(forKey: starterGymKey)
        context.delete(starter)
        context.saveOrReport()
    }

    @discardableResult
    static func makeGym(name: String, typeIDs: [String], context: ModelContext) -> Gym {
        let gym = Gym(name: name)
        context.insert(gym)
        for (offset, typeID) in typeIDs.enumerated() {
            guard let type = EquipmentCatalog.type(typeID) else { continue }
            let item = Equipment(typeID: type.id, name: type.name, increment: type.step)
            item.createdAt = Date().addingTimeInterval(Double(offset))
            context.insert(item)
            item.gym = gym
        }
        return gym
    }
}

/// Sample history used for screenshots and UI tests (launch with `-demoData`).
/// It is produced by "playing" the real suggestion rules for six weeks.
enum DemoData {
    static func seed(_ context: ModelContext, now: Date = Date()) {
        let iron = Store.makeGym(name: "Iron Works", typeIDs: EquipmentCatalog.commonIDs, context: context)
        let harbor = Store.makeGym(name: "Harbor Fitness",
                                   typeIDs: ["dumbbells", "barbell", "cable", "latPulldown", "smith", "legPress", "legCurl", "rowMachine"],
                                   context: context)
        harbor.createdAt = iron.createdAt.addingTimeInterval(1)

        let calendar = Calendar.current
        // Three workouts in each of the six previous calendar weeks (days 1, 3 and 5 of the week).
        var days: [Date] = []
        if let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start {
            for weeksBack in (1...6).reversed() {
                guard let weekStart = calendar.date(byAdding: .weekOfYear, value: -weeksBack, to: thisWeek) else { continue }
                for dayOffset in [1, 3, 5] {
                    if let day = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) { days.append(day) }
                }
            }
        }
        var records: [WorkoutRecord] = []
        for (i, dayStart) in days.enumerated() {
            let start = dayStart.addingTimeInterval(18 * 3600)
            let history = History(records)
            let gym = (i % 5 == 3) ? harbor : iron
            let day = Rotation.nextDay(history: history)
            let plan = Planner.plan(day: day, includeAbs: i % 2 == 0, quick: false, gym: gym.info, history: history, now: start)
            let workout = Store.start(plan: plan, day: day, quick: false, gym: gym, context: context, startedAt: start)
            var clock = start
            for (k, entry) in workout.sortedEntries.enumerated() {
                for set in entry.sortedSets {
                    // Mostly hit the target, sometimes one more, and the last set often one short.
                    let bonus = (i + k) % 3 == 0 ? 1 : 0
                    let fade = (set.index == 2 && (i + k) % 2 == 0) ? 1 : 0
                    set.reps = max(1, set.targetReps + bonus - fade)
                    clock = clock.addingTimeInterval(150)
                    Store.complete(set, in: entry, history: history, context: context, at: clock)
                }
            }
            Store.finish(workout, context: context, at: clock)
            workout.savedToHealth = true
            records.append(workout.record)
        }
    }
}
