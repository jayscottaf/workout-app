import Foundation

// Builds today's workout: which exercise fills each slot at this gym, on which
// equipment, and what weight and reps to aim for.

struct PlannedExercise {
    var exercise: ExerciseDef
    var slotID: String?
    var equipment: EquipmentInfo?
    var historyKey: String
    var range: ClosedRange<Int>
    var increment: Double
    /// Where the weight stack starts (see `StackGrid`), 0 for most.
    var start: Double = 0
    var restSeconds: Int
    var suggestion: Suggestion
    /// Added by you on top of the routine. Done at a gym, it comes back the next time you do that day there.
    var isExtra = false
}

struct SwapOption {
    var exercise: ExerciseDef
    var equipment: EquipmentInfo?
    var historyKey: String
    var isBestMatch: Bool
    /// e.g. "Plate-loaded · last time here 90 lb × 10"
    var detail: String
}

/// An exercise you did lately, with your best set from the last time.
struct RecentUse: Identifiable {
    var exercise: ExerciseDef
    var date: Date
    /// Done at the gym you're at now (or no gym was given).
    var atThisGym: Bool
    var lastSet: SetRecord

    var id: String { exercise.id }

    /// "Last time 90 lb × 10", "Last time 15 reps", with "· other gym" when it was done elsewhere.
    var detail: String {
        let set = SetCount.amount(weight: lastSet.weight, count: lastSet.reps, timed: exercise.isTimed)
        return "Last time \(set)" + (atThisGym ? "" : " · other gym")
    }
}

struct ExerciseIdea {
    var exercise: ExerciseDef
    var muscle: Muscle
    var title: String
    var detail: String
}

enum Rotation {
    /// The day after the one trained most recently. No fixed schedule.
    static func nextDay(history: History) -> DayType {
        history.lastDay?.next ?? Routine.days.first ?? .chestTriceps
    }

    /// Abs is an add-on, offered again once it has been `everyDays` days.
    static func absDue(history: History, everyDays: Int, now: Date = Date()) -> Bool {
        guard let last = history.lastAbsDate else { return true }
        return Progression.daysBetween(last, now) >= everyDays
    }
}

enum Planner {

    // MARK: availability

    static func isAvailable(_ exercise: ExerciseDef, gym: GymInfo?, history: History? = nil) -> Bool {
        guard let gym else { return true }
        if exercise.equipment == EquipmentCatalog.bodyweightID || gym.equipment.contains(where: { $0.matches(exercise.equipment) }) {
            return true
        }
        guard let history else { return false }
        return !previousStations(for: exercise, gym: gym, history: history).isEmpty
    }

    /// Keep an established exercise on its original station if a gym has not yet
    /// added the new, more specific type. A general station alone is insufficient.
    private static func previousStations(for exercise: ExerciseDef, gym: GymInfo, history: History) -> [EquipmentInfo] {
        guard let previous = EquipmentCatalog.previousStation[exercise.equipment] else { return [] }
        return gym.equipment.filter { item in
            item.typeID == previous &&
                !history.sessions(for: HistoryKey.make(exerciseID: exercise.id, equipment: item)).isEmpty
        }
    }

    /// Which piece of equipment at this gym the exercise would use (prefers one you already have history on).
    static func equipment(for exercise: ExerciseDef, gym: GymInfo?, history: History) -> EquipmentInfo? {
        guard let gym else { return nil }
        let current = gym.equipment.filter { $0.matches(exercise.equipment) }
        let matches = current.isEmpty ? previousStations(for: exercise, gym: gym, history: history) : current
        guard matches.count > 1, exercise.equipmentType.category == .machine else { return matches.first }
        if let preferred = matches.first(where: \.preferred) { return preferred }
        // Never depend on storage order. Prefer the most recently used physical station.
        let stations = matches.sorted { $0.id.uuidString < $1.id.uuidString }
        for workout in history.workouts where workout.gymID == gym.id {
            for entry in workout.entries.reversed() where entry.exerciseID == exercise.id && !entry.sets.isEmpty {
                if let station = stations.first(where: { HistoryKey.make(exerciseID: exercise.id, equipment: $0) == entry.historyKey }) {
                    return station
                }
            }
        }
        return stations.first(where: \.confirmed) ?? stations.first
    }

    // MARK: planning

    static func plan(day: DayType, includeAbs: Bool, quick: Bool, gym: GymInfo?, history: History,
                     rangeOverrides: [String: ClosedRange<Int>] = [:], now: Date = Date()) -> [PlannedExercise] {
        var result: [PlannedExercise] = []
        let indexes = quick ? day.quickSlotIndexes : Array(day.slots.indices)
        for index in indexes {
            let slotID = day.slotID(index)
            guard let exercise = choose(defaultID: day.slots[index], slotID: slotID, gym: gym, history: history,
                                        excluding: Set(result.map(\.exercise.id))) else { continue }
            result.append(planExercise(exercise, slotID: slotID, gym: gym, history: history,
                                       rangeOverrides: rangeOverrides, quick: quick, now: now))
        }
        // Extras you added and did last time on this day at this gym come back, after the routine's exercises.
        if !quick {
            for id in history.lastExtras(dayID: day.id, gymID: gym?.id) where !result.contains(where: { $0.exercise.id == id }) {
                guard !ExerciseCatalog.isRetired(id), let exercise = ExerciseCatalog.exercise(id), isAvailable(exercise, gym: gym, history: history) else { continue }
                var planned = planExercise(exercise, slotID: nil, gym: gym, history: history,
                                           rangeOverrides: rangeOverrides, quick: quick, now: now)
                planned.isExtra = true
                result.append(planned)
            }
        }
        if includeAbs {
            result += absPlan(quick: quick, gym: gym, history: history, rangeOverrides: rangeOverrides, now: now,
                              excluding: Set(result.map(\.exercise.id)))
        }
        return result
    }

    static func absPlan(quick: Bool, gym: GymInfo?, history: History, rangeOverrides: [String: ClosedRange<Int>] = [:],
                        now: Date = Date(), excluding: Set<String> = []) -> [PlannedExercise] {
        var result: [PlannedExercise] = []
        let indexes = quick ? [0] : Array(AbsAddOn.slots.indices)
        for index in indexes {
            let slotID = AbsAddOn.slotID(index)
            let taken = excluding.union(result.map(\.exercise.id))
            guard let exercise = choose(defaultID: AbsAddOn.slots[index], slotID: slotID, gym: gym, history: history,
                                        excluding: taken) else { continue }
            result.append(planExercise(exercise, slotID: slotID, gym: gym, history: history,
                                       rangeOverrides: rangeOverrides, quick: quick, now: now))
        }
        return result
    }

    /// Slot choice: what you last did for this slot at this gym, else the default, else the closest thing this gym has.
    static func choose(defaultID: String, slotID: String, gym: GymInfo?, history: History, excluding: Set<String>) -> ExerciseDef? {
        if let lastID = history.lastExercise(slotID: slotID, gymID: gym?.id), !excluding.contains(lastID), !ExerciseCatalog.isRetired(lastID),
           let last = ExerciseCatalog.exercise(lastID), isAvailable(last, gym: gym, history: history) {
            return last
        }
        guard let standard = ExerciseCatalog.exercise(defaultID) else { return nil }
        if isAvailable(standard, gym: gym, history: history), !excluding.contains(standard.id), !ExerciseCatalog.isRetired(standard.id) { return standard }
        return swapOptions(for: standard, gym: gym, history: history, excluding: excluding).first?.exercise
    }

    static func planExercise(_ exercise: ExerciseDef, slotID: String?, gym: GymInfo?, history: History,
                             rangeOverrides: [String: ClosedRange<Int>] = [:], quick: Bool = false,
                             now: Date = Date(), station: EquipmentInfo? = nil) -> PlannedExercise {
        let equipment = station ?? equipment(for: exercise, gym: gym, history: history)
        let key = HistoryKey.make(exerciseID: exercise.id, equipment: equipment)
        let range = rangeOverrides[exercise.id] ?? exercise.range
        let increment = equipment?.increment ?? exercise.equipmentType.step
        let start = equipment?.start ?? 0
        let suggestion = Progression.suggest(sessions: history.sessions(for: key), range: range, increment: increment, start: start,
                                             starterWeight: StarterWeights.weight(for: exercise), bodyweight: exercise.isBodyweight,
                                             timed: exercise.isTimed, assisted: exercise.isAssisted, setCount: quick ? 2 : history.fullCount(for: key, gymID: gym?.id, routine: slotID != nil),
                                             now: now)
        return PlannedExercise(exercise: exercise, slotID: slotID, equipment: equipment, historyKey: key, range: range,
                               increment: increment, start: start, restSeconds: quick ? 60 : exercise.restSeconds, suggestion: suggestion)
    }

    /// Rough length in minutes: about 40 seconds per set plus rest, and a minute to change stations.
    static func estimateMinutes(_ plan: [PlannedExercise]) -> Int {
        let seconds = plan.reduce(0) { $0 + $1.suggestion.targets.count * (40 + $1.restSeconds) + 60 }
        return max(5, Int((Double(seconds) / 60 / 5).rounded()) * 5)
    }

    // MARK: swapping

    /// Equivalent exercises for the same muscle using what this gym has, best first.
    static func swapOptions(for exercise: ExerciseDef, gym: GymInfo?, history: History, excluding: Set<String> = []) -> [SwapOption] {
        let scored: [(Int, SwapOption)] = ExerciseCatalog.all.compactMap { candidate in
            guard candidate.id != exercise.id, !excluding.contains(candidate.id), isAvailable(candidate, gym: gym, history: history) else { return nil }
            let samePattern = candidate.pattern == exercise.pattern
            let sameMuscle = candidate.muscle == exercise.muscle
            guard samePattern || sameMuscle else { return nil }
            let equipment = equipment(for: candidate, gym: gym, history: history)
            let key = HistoryKey.make(exerciseID: candidate.id, equipment: equipment)
            let lastSet = history.sessions(for: key).first?.sets.first
            var score = (samePattern ? 4 : 0) + (sameMuscle ? 2 : 0)
            if candidate.id == exercise.equipmentAlternative?.id { score += 4 }
            if lastSet != nil { score += 1 }
            if equipment?.confirmed == false { score -= 2 }
            if candidate.compound == exercise.compound { score += 1 }
            let option = SwapOption(exercise: candidate, equipment: equipment, historyKey: key, isBestMatch: false,
                                    detail: swapDetail(candidate, lastSet: lastSet, station: equipment))
            return (score, option)
        }
        // Ties: the everyday exercises before the rest of the library, then by name.
        var options = scored.sorted {
            if $0.0 != $1.0 { return $0.0 > $1.0 }
            let a = ExerciseCatalog.moreIDs.contains($0.1.exercise.id), b = ExerciseCatalog.moreIDs.contains($1.1.exercise.id)
            if a != b { return !a }
            return $0.1.exercise.name < $1.1.exercise.name
        }.map(\.1)
        if !options.isEmpty { options[0].isBestMatch = true }
        return options
    }

    /// What to do instead when this gym turns out not to have the exercise's equipment at all.
    /// nil when it needs no equipment or nothing else here does the job.
    static func replacement(whenMissing exercise: ExerciseDef, gym: GymInfo?, history: History, excluding: Set<String> = []) -> ExerciseDef? {
        guard var gym, exercise.equipment != EquipmentCatalog.bodyweightID else { return nil }
        gym.equipment.removeAll { $0.matches(exercise.equipment) }
        return swapOptions(for: exercise, gym: gym, history: history, excluding: excluding).first?.exercise
    }

    // MARK: recently used

    /// Exercises you have logged lately, for "Recently used" at the top of Add and Swap.
    /// Ones done at this gym come first, then ones done only at other gyms; newest first within each.
    /// Only exercises this gym can do are listed, so a machine it doesn't have never shows up.
    static func recentlyUsed(history: History, gym: GymInfo?, group: MuscleGroup? = nil, excluding: Set<String> = [],
                             limit: Int = 5) -> [RecentUse] {
        var here: [RecentUse] = [], elsewhere: [RecentUse] = []
        var seenHere = Set<String>(), seenAnywhere = Set<String>()
        for workout in history.workouts {
            let atThisGym = gym == nil || workout.gymID == gym?.id
            for entry in workout.entries where !entry.sets.isEmpty && !excluding.contains(entry.exerciseID) {
                guard let exercise = ExerciseCatalog.exercise(entry.exerciseID), !ExerciseCatalog.isRetired(exercise.id),
                      group == nil || exercise.muscle.group == group, isAvailable(exercise, gym: gym, history: history) else { continue }
                if atThisGym, exercise.equipmentType.category == .machine, let gym,
                   let station = equipment(for: exercise, gym: gym, history: history),
                   entry.historyKey.contains("@"),
                   HistoryKey.make(exerciseID: exercise.id, equipment: station) != entry.historyKey { continue }
                let best = Stats.bestSet(entry.sets, assisted: exercise.isAssisted) ?? entry.sets[0]
                if atThisGym, !seenHere.contains(exercise.id) {
                    seenHere.insert(exercise.id)
                    here.append(RecentUse(exercise: exercise, date: workout.date, atThisGym: true, lastSet: best))
                } else if !atThisGym, !seenAnywhere.contains(exercise.id) {
                    elsewhere.append(RecentUse(exercise: exercise, date: workout.date, atThisGym: false, lastSet: best))
                }
                seenAnywhere.insert(exercise.id)
            }
        }
        let onlyElsewhere = elsewhere.filter { !seenHere.contains($0.exercise.id) }
        return Array((here + onlyElsewhere).prefix(limit))
    }

    /// Equivalent exercises this gym cannot do (shown greyed out).
    static func unavailableSwaps(for exercise: ExerciseDef, gym: GymInfo?, history: History? = nil) -> [ExerciseDef] {
        guard gym != nil else { return [] }
        // Everyday exercises first; a handful is enough to say what else would work.
        let all = ExerciseCatalog.all.filter {
            $0.id != exercise.id && ($0.pattern == exercise.pattern) && !isAvailable($0, gym: gym, history: history)
        }
        return Array((all.filter { !ExerciseCatalog.moreIDs.contains($0.id) } + all.filter { ExerciseCatalog.moreIDs.contains($0.id) }).prefix(6))
    }

    private static func swapDetail(_ exercise: ExerciseDef, lastSet: SetRecord?, station: EquipmentInfo?) -> String {
        let type = exercise.equipmentType
        switch type.category {
        case .machine:
            let name = station?.name ?? type.loading
            if let lastSet {
                let amount = exercise.isAssisted ? "\(Fmt.lb(lastSet.weight)) help × \(lastSet.reps)" : SetCount.amount(weight: lastSet.weight, count: lastSet.reps, timed: exercise.isTimed)
                return "\(name) · last time \(amount)"
            }
            return "\(name) · first time here"
        case .freeWeight:
            if let lastSet { return "Free weight · same history at every gym · \(Fmt.lb(lastSet.weight)) × \(lastSet.reps)" }
            return "Free weight · no history yet"
        case .bodyweight:
            if let lastSet { return "Last time \(SetCount.amount(weight: lastSet.weight, count: lastSet.reps, timed: exercise.isTimed))" }
            return "Body weight · no history yet"
        }
    }

    // MARK: ideas

    /// Extra exercises worth adding today: muscles that have gone longest without work,
    /// limited to what this gym has and not already in today's plan.
    static func ideas(history: History, gym: GymInfo?, plannedExerciseIDs: Set<String>, staleAfterDays: Int = 7,
                      limit: Int = 2, now: Date = Date()) -> [ExerciseIdea] {
        guard !history.workouts.isEmpty else { return [] }
        let planned = plannedExerciseIDs.compactMap { ExerciseCatalog.exercise($0) }
        let coveredToday = Set(planned.map(\.muscle))
        let lastTrained = history.lastTrained()

        let stale: [(Muscle, Int?)] = Muscle.allCases.compactMap { muscle in
            guard muscle != .abs, !coveredToday.contains(muscle) else { return nil }
            guard let date = lastTrained[muscle] else { return (muscle, nil) }
            let days = Progression.daysBetween(date, now)
            return days >= staleAfterDays ? (muscle, days) : nil
        }
        // Longest gap first; muscles never trained at all come after those.
        let ordered = stale.sorted { ($0.1 ?? -1) > ($1.1 ?? -1) }

        var ideas: [ExerciseIdea] = []
        for (muscle, days) in ordered {
            let candidates = ExerciseCatalog.all.filter {
                $0.muscle == muscle && !plannedExerciseIDs.contains($0.id) && isAvailable($0, gym: gym)
            }
            // Prefer something you have done before, then simple isolation moves.
            let pick = candidates.first { history.hasHistory(HistoryKey.make(exerciseID: $0.id, equipment: equipment(for: $0, gym: gym, history: history))) }
                ?? candidates.first { !$0.compound } ?? candidates.first
            guard let pick else { continue }
            let verb = muscle.isPlural ? "are" : "is"
            let when = days.map { "Not trained in \($0) days" } ?? "Not trained yet"
            let place = gym.map { _ in " · \(pick.name) is here" } ?? " · try \(pick.name)"
            ideas.append(ExerciseIdea(exercise: pick, muscle: muscle, title: "\(muscle.title) \(verb) due", detail: when + place))
            if ideas.count == limit { break }
        }
        return ideas
    }
}
