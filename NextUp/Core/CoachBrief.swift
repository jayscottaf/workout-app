import Foundation

// The end-of-workout coach: a two-line verdict, one tip for next time, and at most one gap in your split
// with a one-tap fix. Everything here is plain rules. The app's own progression rules pick every weight;
// the on-device AI (Services/AICoach.swift) only puts these facts into friendlier words, and when it can't
// run, or when its words don't match the facts, nothing from it is shown.

enum CoachBrief {

    /// One exercise from the workout that just ended, with what the app knows about it at this gym.
    struct Exercise {
        var exerciseID: String
        var name: String
        /// Today's finished sets.
        var sets: [SetRecord]
        /// Earlier sessions on the same equipment, newest first (today not included).
        var earlier: [Session]
        var range: ClosedRange<Int>
        var increment: Double
        /// Where the weight stack's numbers begin (2.5 on a 2.5, 7.5, 12.5 … stack), 0 for most.
        var start: Double = 0
        var bodyweight = false
        var timed = false
        var assisted = false
        /// The machine at this gym ("Chest press machine"), empty for free weights.
        var machine = ""
        /// Your saved settings for that machine at this gym ("Seat 4, back pad 2").
        var settings = ""
        /// The Smith bar at this gym, in pounds, when the exercise is on a Smith machine.
        var smithBar: Double?

        var top: SetRecord? { sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) } }
        var last: Session? { earlier.first }
    }

    struct Input {
        var title: String
        var gymName: String
        var date: Date
        var minutes: Int
        var exercises: [Exercise]
    }

    /// How an exercise went compared with last time.
    enum Outcome: Equatable {
        case first, better, same, worse
    }

    /// What the coach says. `verdict` is two short sentences, `tip` one.
    struct Brief: Equatable, Codable {
        var verdict: String
        var tip: String
    }

    // MARK: facts

    static func outcome(_ exercise: Exercise) -> Outcome {
        guard let last = exercise.last, !last.sets.isEmpty else { return .first }
        var up = 0, down = 0
        for (index, set) in exercise.sets.enumerated() {
            guard index < last.sets.count else { break }
            let before = last.sets[index]
            // Assisted machines: less help is the better set.
            let heavier = exercise.assisted ? set.weight < before.weight : set.weight > before.weight
            let lighter = exercise.assisted ? set.weight > before.weight : set.weight < before.weight
            if heavier || (set.weight == before.weight && set.reps > before.reps) { up += 1 }
            else if lighter || (set.weight == before.weight && set.reps < before.reps) { down += 1 }
        }
        if up > down { return .better }
        if down > up { return .worse }
        return .same
    }

    /// What the app will suggest next time for this exercise, by the same rules the Today screen uses.
    static func nextTime(_ exercise: Exercise, on date: Date) -> Suggestion {
        let today = Session(date: date, sets: exercise.sets)
        return Progression.suggest(sessions: [today] + exercise.earlier, range: exercise.range, increment: exercise.increment,
                                   start: exercise.start, starterWeight: 0, bodyweight: exercise.bodyweight,
                                   timed: exercise.timed, assisted: exercise.assisted, now: date)
    }

    /// "72.5 lb on the stack, seat 4", "135 lb (each side: 45 + 10 on the 25 lb bar)", or just "60 lb".
    static func whereText(_ exercise: Exercise, weight: Double) -> String {
        var text = Fmt.lb(weight)
        if exercise.start > 0 { text += " on the stack" }
        if let bar = exercise.smithBar, let plates = Plates.text(total: weight, bar: bar) {
            text += " (\(plates.prefix(1).lowercased() + plates.dropFirst()) on the \(Fmt.lb(bar)) bar)"
        }
        let settings = exercise.settings.trimmingCharacters(in: .whitespacesAndNewlines)
        if !settings.isEmpty { text += ", \(settings.prefix(1).lowercased() + settings.dropFirst())" }
        return text
    }

    private static func setText(_ set: SetRecord, timed: Bool) -> String {
        if timed { return set.weight > 0 ? "\(Fmt.lb(set.weight)) for \(set.reps) seconds" : "\(set.reps) seconds" }
        return set.weight > 0 ? "\(Fmt.weight(set.weight)) × \(set.reps)" : "\(set.reps) reps"
    }

    // MARK: the rule-based brief

    /// The verdict and tip from the rules alone. Also what the AI is asked to reword, and its safety net.
    static func brief(_ input: Input) -> Brief? {
        let done = input.exercises.filter { !$0.sets.isEmpty }
        guard !done.isEmpty else { return nil }
        let outcomes = done.map { ($0, outcome($0)) }
        let compared = outcomes.filter { $0.1 != .first }
        let better = compared.filter { $0.1 == .better }
        let worse = compared.filter { $0.1 == .worse }
        let records = done.reduce(0) { $0 + $1.sets.filter(\.isPR).count }
        let sets = done.reduce(0) { $0 + $1.sets.count }

        // Line 1: the overall call.
        var first: String
        if compared.count == 1, let only = compared.first {
            switch only.1 {
            case .better: first = "Strong session: you beat last time on \(only.0.name)"
            case .worse: first = "A tougher session today: \(only.0.name) came in under last time. Every lifter has these days"
            default: first = "Steady session: you matched last time on \(only.0.name)"
            }
            first += only.1 != .worse && records > 0 ? " and set \(records == 1 ? "a record" : "\(records) records")." : "."
        } else if compared.isEmpty {
            first = "\(input.title) is logged: \(sets) sets, all firsts, so every one is now a number to beat."
        } else if better.count * 2 >= compared.count {
            first = "Strong session: you beat last time on \(better.count) of \(compared.count) exercises"
            first += records > 0 ? " and set \(records == 1 ? "a record" : "\(records) records")." : "."
        } else if worse.count * 2 > compared.count {
            first = "A tougher session today: \(worse.count) of \(compared.count) exercises came in under last time. Every lifter has these days."
        } else {
            first = "Steady session: you matched or beat last time on \(compared.count - worse.count) of \(compared.count) exercises"
            first += records > 0 ? " and set \(records == 1 ? "a record" : "\(records) records")." : "."
        }

        // Line 2: the standout, or what held up.
        var second = ""
        if let star = better.max(by: { gain($0.0) < gain($1.0) })?.0, let top = star.top, let before = star.last?.sets.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }) {
            second = "\(star.name) led the way: \(setText(top, timed: star.timed)), up from \(setText(before, timed: star.timed))."
        } else if let shortfall = worse.first?.0 {
            second = "\(shortfall.name) was lighter than last time; the plan keeps it steady so you can build back."
        } else if let longest = done.max(by: { $0.sets.count < $1.sets.count }), let top = longest.top {
            second = "\(longest.name) topped out at \(setText(top, timed: longest.timed))."
        }

        return Brief(verdict: [first, second].filter { !$0.isEmpty }.joined(separator: " "),
                     tip: tip(done, date: input.date))
    }

    /// The one most useful thing for next time: a step up first, then a back-off, then the rep to chase.
    static func tip(_ exercises: [Exercise], date: Date) -> String {
        let plans = exercises.map { (exercise: $0, plan: nextTime($0, on: date)) }
        if let up = plans.first(where: { $0.plan.kind == .increase }) {
            let weights = up.plan.targets.map(\.weight)
            let weight = (up.exercise.assisted ? weights.min() : weights.max()) ?? 0
            let low = up.exercise.range.lowerBound
            if up.exercise.assisted {
                return "\(up.exercise.name) gets less help: \(whereText(up.exercise, weight: weight)). Aim for \(low) or more."
            }
            return "\(up.exercise.name) moves up to \(whereText(up.exercise, weight: weight)). Aim for \(low) or more."
        }
        if let down = plans.first(where: { $0.plan.kind == .backOff && !$0.exercise.assisted }) {
            let weight = down.plan.targets.map(\.weight).max() ?? 0
            return "\(down.exercise.name) drops to \(whereText(down.exercise, weight: weight)) to rebuild, then climbs again."
        }
        if let hold = plans.first(where: { $0.plan.kind == .hold }) {
            return "Hold \(hold.exercise.name) where it is and match today with clean reps before pushing on."
        }
        if let same = plans.first(where: { !$0.exercise.bodyweight && $0.plan.kind == .progress && ($0.plan.targets.first?.weight ?? 0) > 0 }),
           let weight = same.plan.targets.map(\.weight).max() {
            return "Stay at \(whereText(same.exercise, weight: weight)) on \(same.exercise.name) and add a rep where you can: \(same.exercise.range.upperBound) on every set earns the next step."
        }
        if let exercise = exercises.first {
            return exercise.timed ? "Hold each \(exercise.name) 5 seconds longer." : "Aim for one more rep per set on \(exercise.name)."
        }
        return ""
    }

    /// How much better today's best set was than last time's, roughly (estimated one-rep max gain).
    private static func gain(_ exercise: Exercise) -> Double {
        guard let top = exercise.top, let before = exercise.last?.sets.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }) else { return 0 }
        if top.weight == 0 && before.weight == 0 { return Double(top.reps - before.reps) }
        let now = Stats.e1RM(weight: top.weight, reps: top.reps), then = Stats.e1RM(weight: before.weight, reps: before.reps)
        return exercise.assisted ? then - now : now - then
    }

    // MARK: what the AI is given

    /// The facts the on-device AI may use, one per line. It is told to use no other numbers.
    static func facts(_ input: Input, brief: Brief) -> String {
        var lines = ["Workout: \(input.title)" + (input.gymName.isEmpty ? "" : " at \(input.gymName)") + ", \(input.minutes) minutes."]
        for exercise in input.exercises where !exercise.sets.isEmpty {
            var line = "- \(exercise.name): " + exercise.sets.map { setText($0, timed: exercise.timed) }.joined(separator: ", ")
            switch outcome(exercise) {
            case .first: line += " (first time)"
            case .better: line += " (better than last time"
            case .same: line += " (same as last time"
            case .worse: line += " (under last time"
            }
            if let last = exercise.last, outcome(exercise) != .first {
                line += ": " + last.sets.map { setText($0, timed: exercise.timed) }.joined(separator: ", ") + ")"
            }
            let records = exercise.sets.filter(\.isPR).count
            if records > 0 { line += ", \(records == 1 ? "a personal record" : "\(records) personal records")" }
            line += ". Rep range \(exercise.range.lowerBound) to \(exercise.range.upperBound)."
            if !exercise.machine.isEmpty { line += " Machine: \(exercise.machine)." }
            lines.append(line)
        }
        lines.append("Summary to reword: \(brief.verdict)")
        lines.append("Tip for next time (keep every number exactly): \(brief.tip)")
        return lines.joined(separator: "\n")
    }

    /// True when every number in `text` also appears in `facts`, so the AI added no weights, reps or counts of its own.
    static func usesOnlyKnownNumbers(_ text: String, facts: String) -> Bool {
        let known = Set(numbers(in: facts))
        return numbers(in: text).allSatisfy { known.contains($0) }
    }

    static func numbers(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for character in text {
            if character.isNumber || (character == "." && !current.isEmpty) {
                current.append(character)
            } else {
                if !current.isEmpty { result.append(current.hasSuffix(".") ? String(current.dropLast()) : current) }
                current = ""
            }
        }
        if !current.isEmpty { result.append(current.hasSuffix(".") ? String(current.dropLast()) : current) }
        return result.map { $0.replacingOccurrences(of: ",", with: "") }
    }

    /// Keeps the model's words only where they stick to the facts: no new numbers anywhere, and the tip
    /// still carries every number of the rules' tip (the weight, the stack, the seat). Otherwise the rules' words.
    static func checked(_ reply: Brief, rules: Brief, facts: String) -> Brief {
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let verdict = clean(reply.verdict)
        let tip = clean(reply.tip)
        let verdictOK = !verdict.isEmpty && verdict.count <= 320 && usesOnlyKnownNumbers(verdict, facts: facts)
        let tipOK = !tip.isEmpty && tip.count <= 240 && usesOnlyKnownNumbers(tip, facts: facts)
            && Set(numbers(in: rules.tip)).isSubset(of: Set(numbers(in: tip)))
        return Brief(verdict: verdictOK ? verdict : rules.verdict, tip: tipOK ? tip : rules.tip)
    }

    // MARK: balance across the split

    /// A muscle your split has been missing, with one exercise to fix it and the routine day it belongs on.
    struct Gap: Equatable {
        var muscle: Muscle
        /// Whole weeks since the muscle had a set's worth of work (2 means "two weeks").
        var weeks: Int
        var exercise: ExerciseDef
        /// Index into the routine's days.
        var dayIndex: Int
        var dayTitle: String

        var text: String {
            "No \(muscle.title.lowercased()) work in \(weeks == 2 ? "two" : weeks == 3 ? "three" : "\(weeks)") weeks."
        }
        var addText: String { "Add \(exercise.name) to \(dayTitle)" }
    }

    /// Muscles the coach watches. Abs have their own reminder, and lower back and glutes get plenty as helpers.
    static let watched: [Muscle] = [.rearDelts, .hamstrings, .calves, .triceps, .biceps, .upperBack, .lats, .delts, .quads, .chest]

    /// The muscle with the longest stretch of no work, when it is two weeks or more and nothing in your routine trains it.
    /// Quiet for new lifters (needs three weeks of history) and for muscles you said to leave alone (`dismissed`).
    static func gap(history: History, days: [DayType], gym: GymInfo?, now: Date = Date(),
                    dismissed: Set<String> = [], calendar: Calendar = .current) -> Gap? {
        guard let oldest = history.workouts.last?.date, now.timeIntervalSince(oldest) >= 21 * 86_400, !days.isEmpty else { return nil }
        let inRoutine = Set(days.flatMap(\.slots).compactMap { ExerciseCatalog.exercise($0)?.muscle })
        var best: (muscle: Muscle, days: Int)?
        for muscle in watched where !inRoutine.contains(muscle) && !dismissed.contains(muscle.rawValue) {
            let last = lastWorked(muscle, history: history)
            let since = last.map { Int(now.timeIntervalSince($0) / 86_400) } ?? Int(now.timeIntervalSince(oldest) / 86_400)
            guard since >= 14 else { continue }
            if best == nil || since > best!.days { best = (muscle, since) }
        }
        guard let pick = best,
              let exercise = MuscleMap.suggestion(gym: gym, history: history, where: { $0.muscle == pick.muscle }) else { return nil }
        let index = dayIndex(for: pick.muscle, days: days, after: history.lastDay)
        return Gap(muscle: pick.muscle, weeks: min(pick.days / 7, 8), exercise: exercise, dayIndex: index, dayTitle: days[index].title)
    }

    /// The last day a muscle got a set's worth: one set as the main muscle, or two as a helper.
    static func lastWorked(_ muscle: Muscle, history: History) -> Date? {
        for workout in history.workouts {
            var credit = 0.0
            for entry in workout.entries {
                guard let exercise = ExerciseCatalog.exercise(entry.exerciseID) else { continue }
                if exercise.muscle == muscle { credit += Double(entry.sets.count) }
                else if exercise.secondary.contains(muscle) { credit += Double(entry.sets.count) * MuscleMap.helperCredit }
            }
            if credit >= 1 { return workout.date }
        }
        return nil
    }

    /// The routine day a muscle fits best: the next day (after the one just done) that trains its group, else the next day.
    static func dayIndex(for muscle: Muscle, days: [DayType], after lastDay: DayType?) -> Int {
        let startAt = lastDay.flatMap { last in days.firstIndex { $0.id == last.id } }.map { ($0 + 1) % days.count } ?? 0
        let order = (0..<days.count).map { (startAt + $0) % days.count }
        // Helpers count: rear delts sit well on a back day (rows work them), hamstrings on a leg day.
        let partners: [Muscle: [MuscleGroup]] = [.rearDelts: [.shoulders, .back], .upperBack: [.back], .lats: [.back]]
        let groups = partners[muscle] ?? [muscle.group]
        for group in groups {
            if let index = order.first(where: { days[$0].groups.contains(group) }) { return index }
        }
        for group in groups {
            if let index = order.first(where: { index in days[index].slots.contains { ExerciseCatalog.exercise($0)?.muscle.group == group } }) {
                return index
            }
        }
        return startAt
    }
}

// MARK: - Send to ChatGPT

/// A plain-text summary of one workout, written to paste into ChatGPT, Claude or a message.
enum WorkoutShareText {
    struct Exercise {
        var name: String
        var sets: [SetRecord]
        var timed = false
        var range: ClosedRange<Int>
        var lastTime: [SetRecord]?
        var settings = ""
    }

    static func make(title: String, date: Date, gymName: String, minutes: Int, exercises: [Exercise],
                     nextTime: String = "", calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        var lines = ["My workout from Next Up: \(title), \(formatter.string(from: date))"
                     + (gymName.isEmpty ? "" : " at \(gymName)") + ", \(minutes) min."]
        lines.append("Weights are in \(Units.symbol).")
        lines.append("")
        for exercise in exercises where !exercise.sets.isEmpty {
            let sets = exercise.sets.map { set -> String in
                var text = exercise.timed ? (set.weight > 0 ? "\(Fmt.weight(set.weight)) for \(set.reps) s" : "\(set.reps) s")
                                          : (set.weight > 0 ? "\(Fmt.weight(set.weight)) × \(set.reps)" : "\(set.reps) reps")
                if set.isPR { text += " (record)" }
                if let effort = set.effort { text += " (\(effort.title.lowercased()))" }
                return text
            }
            var line = "• \(exercise.name): \(sets.joined(separator: ", "))"
            line += exercise.timed ? " (aim \(exercise.range.lowerBound) to \(exercise.range.upperBound) s)"
                                   : " (aim \(exercise.range.lowerBound) to \(exercise.range.upperBound) reps)"
            if let last = exercise.lastTime, !last.isEmpty {
                line += ". Last time: " + last.map { $0.weight > 0 ? "\(Fmt.weight($0.weight)) × \($0.reps)" : "\($0.reps)" }.joined(separator: ", ")
            }
            lines.append(line)
        }
        if !nextTime.isEmpty {
            lines.append("")
            lines.append("Next Up's plan: \(nextTime)")
        }
        lines.append("")
        lines.append("How did this go, and what one or two things should I change next time? Keep it short.")
        return lines.joined(separator: "\n")
    }
}
