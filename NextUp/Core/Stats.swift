import Foundation

// Records, estimated strength, weekly goal streak, weekly volume and the monthly recap.

enum PRKind: String, Codable {
    case weight, reps, strength, assistance, hold

    func text(weight: Double, reps: Int) -> String {
        switch self {
        case .assistance: return "Least assistance for \(reps) reps"
        case .hold: return "Longest hold"
        case .weight: return "Heaviest weight yet"
        case .reps: return weight > 0 ? "Most reps at \(Fmt.lb(weight))" : "Most reps yet"
        case .strength: return "Best estimated strength"
        }
    }
}

/// Which dates to write under a chart.
enum ChartLabels {
    /// Up to `most` of `positions` (ascending), evenly spread and at least `minimumGap` apart.
    /// Keeps the first and the last when two or more fit; when only one fits, the last.
    /// `place` is where a label is really drawn, for labels moved in from the edges.
    static func spread(_ positions: [Int], minimumGap: Double, most: Int = 4,
                       place: (Int) -> Double = { Double($0) }) -> [Int] {
        guard let last = positions.last else { return [] }
        var count = min(most, positions.count)
        while count > 1 {
            let step = Double(positions.count - 1) / Double(count - 1)
            let picked = (0..<count).map { positions[Int((Double($0) * step).rounded())] }
            if zip(picked, picked.dropFirst()).allSatisfy({ place($1) - place($0) >= minimumGap }) { return picked }
            count -= 1
        }
        return [last]
    }

    /// The middle of a label `width` wide under `x`, moved in so none of it leaves 0...`total`.
    static func center(_ x: Double, width: Double, total: Double) -> Double {
        guard total > width else { return total / 2 }
        return min(max(x, width / 2), total - width / 2)
    }
}

enum Stats {

    /// Estimated one-rep max (Epley formula): the most you could likely lift once.
    static func e1RM(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        return reps == 1 ? weight : weight * (1 + Double(reps) / 30)
    }

    /// Is this set a personal record compared with everything logged before it on the same equipment?
    /// The very first session never counts (there is nothing to beat yet).
    /// Weighted exercises: the heaviest weight yet, more reps at that heaviest weight, or the best estimated strength.
    /// A light set with a lot of reps is not a record.
    static func detectPR(weight: Double, reps: Int, prior: [SetRecord], assisted: Bool = false, timed: Bool = false,
                         bodyweight: Bool = false) -> PRKind? {
        guard !prior.isEmpty, reps > 0 else { return nil }
        if timed {
            return reps > (prior.map(\.reps).max() ?? 0) ? .hold : nil
        }
        if assisted {
            let comparable = prior.filter { $0.reps >= reps }.map(\.weight)
            if let least = comparable.min(), weight < least { return .assistance }
            let harder = prior.filter { $0.weight <= weight }
            if let best = harder.map(\.reps).max(), reps > best { return .reps }
            return nil
        }
        let maxWeight = prior.map(\.weight).max() ?? 0
        if weight > 0, weight > maxWeight { return .weight }
        if bodyweight || weight >= maxWeight {
            let bestRepsAtThisWeightOrMore = prior.filter { $0.weight >= weight }.map(\.reps).max() ?? 0
            if reps > bestRepsAtThisWeightOrMore { return .reps }
        }
        // The estimate is only fair up to 12 reps. An earlier longer set still counts for its first 12.
        guard bodyweight || reps <= strengthReps else { return nil }
        let bestStrength = prior.map { e1RM(weight: $0.weight, reps: bodyweight ? $0.reps : min($0.reps, strengthReps)) }.max() ?? 0
        if weight > 0, e1RM(weight: weight, reps: reps) > bestStrength + 0.01 { return .strength }
        return nil
    }

    /// Sets longer than this say little about strength.
    static let strengthReps = 12

    /// The records in one exercise of one workout, one value per set: at most one, on its best set.
    /// `past` is everything logged before this workout. A later record takes the badge,
    /// unless it was on an easier weight than the one that has it.
    static func entryKinds(_ sets: [SetRecord], past: [SetRecord], assisted: Bool = false, timed: Bool = false,
                           bodyweight: Bool = false) -> [PRKind?] {
        var kinds = [PRKind?](repeating: nil, count: sets.count)
        guard !past.isEmpty else { return kinds }
        var held: Int?
        for (i, set) in sets.enumerated() {
            guard let kind = detectPR(weight: set.weight, reps: set.reps, prior: past + sets[..<i],
                                      assisted: assisted, timed: timed, bodyweight: bodyweight) else { continue }
            if let best = held {
                let easier = assisted ? set.weight > sets[best].weight : set.weight < sets[best].weight
                if easier, !timed, kinds[best] != .strength { continue }
                kinds[best] = nil
            }
            kinds[i] = kind
            held = i
        }
        return kinds
    }

    /// One exercise inside one workout, for `recordKinds`.
    struct RecordInput {
        var historyKey: String
        var sets: [SetRecord]
        var assisted = false
        var timed = false
        var bodyweight = false
    }

    /// Work out again which sets were personal records, after a past workout was edited.
    /// `workouts` is oldest first. The result has the same shape: one value per set.
    /// Each set is compared with every earlier workout plus the earlier sets of its own exercise (see `entryKinds`).
    static func recordKinds(_ workouts: [[RecordInput]]) -> [[[PRKind?]]] {
        var past: [String: [SetRecord]] = [:]
        var result: [[[PRKind?]]] = []
        for workout in workouts {
            var kinds: [[PRKind?]] = []
            for entry in workout {
                kinds.append(entryKinds(entry.sets, past: past[entry.historyKey] ?? [], assisted: entry.assisted,
                                        timed: entry.timed, bodyweight: entry.bodyweight))
            }
            for entry in workout { past[entry.historyKey, default: []] += entry.sets }
            result.append(kinds)
        }
        return result
    }

    static func bestSet(_ sets: [SetRecord], assisted: Bool) -> SetRecord? {
        sets.max { (assisted ? -$0.weight : $0.weight, $0.reps) < (assisted ? -$1.weight : $1.weight, $1.reps) }
    }

    /// Compare the least assistance used for the same number of reps across visits.
    static func assistanceSeries(_ sessions: [Session], reps: Int) -> [(date: Date, value: Double)] {
        sessions.reversed().compactMap { session in
            guard let least = session.sets.filter({ $0.reps == reps }).map(\.weight).min() else { return nil }
            return (session.date, least)
        }
    }

    /// Best estimated strength per session, oldest first (for the chart).
    static func strengthSeries(_ sessions: [Session]) -> [(date: Date, value: Double)] {
        sessions.reversed().compactMap { session in
            let best = session.sets.map { e1RM(weight: $0.weight, reps: $0.reps) }.max() ?? 0
            return best > 0 ? (session.date, best) : nil
        }
    }

    /// Sets per muscle group in the week containing `date`. A full set for the main muscle's group and half a set
    /// for each other group a helper muscle belongs to (a bench press adds half a set to triceps and shoulders).
    static func weeklySets(_ workouts: [WorkoutRecord], weekOf date: Date, calendar: Calendar = .current) -> [MuscleGroup: Double] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return [:] }
        var result: [MuscleGroup: Double] = [:]
        for workout in workouts where week.contains(workout.date) {
            for entry in workout.entries {
                guard let exercise = ExerciseCatalog.exercise(entry.exerciseID) else { continue }
                let count = Double(entry.sets.count)
                let main = exercise.muscle.group
                result[main, default: 0] += count
                for group in Set(exercise.secondary.map(\.group)) where group != main {
                    result[group, default: 0] += count * MuscleMap.helperCredit
                }
            }
        }
        return result
    }
}

struct WeekStatus: Equatable {
    var thisWeek: Int
    var goal: Int
    /// Weeks in a row that reached the goal. The current week counts once it is reached,
    /// and an unfinished current week never breaks the streak.
    var streak: Int
    /// This week's lifting sessions and cardio days. `thisWeek` is their sum when cardio counts.
    var lifts: Int = 0
    var cardio: Int = 0
    /// The longest run of weeks in a row that reached the goal, ever (the current streak included).
    /// When a streak ends, this is what's left to beat.
    var best: Int = 0

    var goalReached: Bool { thisWeek >= goal }
    var remaining: Int { max(0, goal - thisWeek) }
}

enum Streak {
    /// `cardioDates` include phone entries and Apple Health workouts. Each day with cardio counts once,
    /// whatever else happened that day, so two walks in a day don't count twice.
    static func status(dates: [Date], cardioDates: [Date] = [], goal: Int, now: Date = Date(),
                       calendar: Calendar = .current) -> WeekStatus {
        let goal = max(1, goal)
        guard let thisWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start else {
            return WeekStatus(thisWeek: 0, goal: goal, streak: 0)
        }
        var lifts: [Date: Int] = [:]
        for date in dates {
            if let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start { lifts[start, default: 0] += 1 }
        }
        var cardio: [Date: Int] = [:]
        for day in Set(cardioDates.map { calendar.startOfDay(for: $0) }) {
            if let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start { cardio[start, default: 0] += 1 }
        }
        func total(_ week: Date) -> Int { (lifts[week] ?? 0) + (cardio[week] ?? 0) }
        let thisWeek = total(thisWeekStart)
        var streak = thisWeek >= goal ? 1 : 0
        var cursor = thisWeekStart
        while let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor), total(previous) >= goal {
            streak += 1
            cursor = previous
        }
        // Longest run of goal weeks: walk every reached week, oldest first, counting weeks that follow on.
        var best = streak
        var run = 0
        var previousWeek: Date?
        let reached = Set(lifts.keys).union(cardio.keys).filter { total($0) >= goal && $0 <= thisWeekStart }.sorted()
        for week in reached {
            if let previousWeek, calendar.date(byAdding: .weekOfYear, value: 1, to: previousWeek) == week {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previousWeek = week
        }
        return WeekStatus(thisWeek: thisWeek, goal: goal, streak: streak,
                          lifts: lifts[thisWeekStart] ?? 0, cardio: cardio[thisWeekStart] ?? 0, best: best)
    }
}

struct MonthlyRecap {
    var monthTitle: String
    var workouts: Int
    var sets: Int
    var volume: Double
    var records: Int
    var topGroup: MuscleGroup?
    /// Exercise with the biggest estimated-strength gain inside the month.
    var bestGain: (name: String, gain: Double)?
    var cardioSessions: Int
    var cardioMiles: Double

    /// The recap as plain sentences.
    var lines: [String] {
        guard workouts > 0 || cardioSessions > 0 else { return ["No workouts logged this month yet."] }
        var lines: [String] = []
        if workouts > 0 {
            lines.append("You lifted \(workouts) time\(workouts == 1 ? "" : "s") for \(sets) sets in total.")
            lines.append("That is \(Int(Units.shown(volume)).formatted()) \(Units.symbol) moved.")
        }
        if records > 0 { lines.append("You set \(records) personal record\(records == 1 ? "" : "s").") }
        if let bestGain, bestGain.gain >= 1 {
            lines.append("Biggest gain: \(bestGain.name), up about \(Int(Units.shown(bestGain.gain).rounded())) \(Units.symbol) in estimated strength.")
        }
        if let topGroup { lines.append("Most-trained area: \(topGroup.title.lowercased()).") }
        if cardioSessions > 0 {
            lines.append("Cardio: \(cardioSessions) session\(cardioSessions == 1 ? "" : "s")\(cardioMiles > 0 ? ", \(Units.distance(miles: cardioMiles))" : "").")
        }
        return lines
    }
}

enum Recap {
    static func make(for month: Date, history: History, cardioSessions: Int = 0, cardioMiles: Double = 0,
                     calendar: Calendar = .current) -> MonthlyRecap {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "LLLL yyyy"
        let title = formatter.string(from: month)
        guard let interval = calendar.dateInterval(of: .month, for: month) else {
            return MonthlyRecap(monthTitle: title, workouts: 0, sets: 0, volume: 0, records: 0, topGroup: nil,
                                bestGain: nil, cardioSessions: cardioSessions, cardioMiles: cardioMiles)
        }
        let inMonth = history.workouts.filter { interval.contains($0.date) }

        var groupSets: [MuscleGroup: Int] = [:]
        var firstAndLast: [String: (first: Double, last: Double, exerciseID: String)] = [:]
        for workout in inMonth.reversed() { // oldest first
            for entry in workout.entries where !entry.sets.isEmpty {
                if let group = ExerciseCatalog.exercise(entry.exerciseID)?.muscle.group {
                    groupSets[group, default: 0] += entry.sets.count
                }
                let def = ExerciseCatalog.exercise(entry.exerciseID)
                if def?.isAssisted == true || def?.isTimed == true { continue }
                let best = entry.sets.map { Stats.e1RM(weight: $0.weight, reps: $0.reps) }.max() ?? 0
                guard best > 0 else { continue }
                if let existing = firstAndLast[entry.historyKey] {
                    firstAndLast[entry.historyKey] = (existing.first, best, entry.exerciseID)
                } else {
                    firstAndLast[entry.historyKey] = (best, best, entry.exerciseID)
                }
            }
        }
        let gain = firstAndLast.values
            .map { (name: ExerciseCatalog.exercise($0.exerciseID)?.name ?? $0.exerciseID, gain: $0.last - $0.first) }
            .max { $0.gain < $1.gain }

        return MonthlyRecap(
            monthTitle: title,
            workouts: inMonth.count,
            sets: inMonth.reduce(0) { $0 + $1.totalSets },
            volume: inMonth.reduce(0) { $0 + $1.totalVolume },
            records: inMonth.reduce(0) { $0 + $1.prCount },
            topGroup: groupSets.max { $0.value != $1.value ? $0.value < $1.value : $0.key.rawValue > $1.key.rawValue }?.key,
            bestGain: gain.flatMap { $0.gain > 0 ? $0 : nil },
            cardioSessions: cardioSessions,
            cardioMiles: cardioMiles
        )
    }
}
