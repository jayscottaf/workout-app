import Foundation

// The weight-and-reps suggestion rules.
//
//  - Work inside a rep range (say 8 to 12) at one weight.
//  - Hit the top of the range on every set  -> next time go up one real step on that equipment.
//  - Otherwise                              -> same weight, aim for one more rep per set.
//  - Two sessions in a row with no progress -> hold; if reps fell below the range, back off ~10%.
//  - Different weights per set               -> each set is judged by itself: it goes up, holds or backs off alone.
//  - Two to four weeks away                 -> ~10% lighter, except sets that reached the top of the range
//                                              or where one step would be a big cut: those keep their weight.
//  - More than four weeks away              -> start ~10% lighter.

struct SetTarget: Equatable {
    var weight: Double
    var reps: Int
    var lastWeight: Double?
    var lastReps: Int?
    /// Assisted machines: the number is help, so less of it is the harder, forward step.
    var assisted = false
    var timed = false

    /// One line shown next to the set, e.g. "Last time 120 × 10 · beat it with 11".
    var beatText: String {
        guard let lastWeight, let lastReps else {
            if timed { return "First hold · count seconds" }
            if assisted { return "More help makes the set easier" }
            return "Find a weight that feels right"
        }
        if timed { return "Last time \(lastReps) seconds · aim for \(reps)" }
        let last = lastWeight > 0 ? "\(Fmt.weight(lastWeight)) × \(lastReps)" : "\(lastReps) reps"
        if assisted {
            if weight < lastWeight { return "Less help than \(last) · aim for \(reps) or more" }
            if weight > lastWeight { return "More help than \(last) · aim for \(reps)" }
        }
        if weight > lastWeight { return "Up from \(last) · aim for \(reps) or more" }
        if weight < lastWeight { return "Lighter than \(last) · aim for \(reps)" }
        if reps > lastReps { return "Last time \(last) · beat it with \(reps)" }
        if reps < lastReps { return "Last time \(last) · aim for \(reps)" }
        return "Last time \(last) · match it"
    }
}

enum SuggestionKind: String {
    case firstTime, progress, increase, hold, backOff, layoff
}

struct Suggestion {
    var kind: SuggestionKind
    var targets: [SetTarget]
    /// Plain-language reason, shown on the exercise card.
    var explanation: String
}

struct ProgressionConfig {
    var layoffDays = 14
    var layoffFactor = 0.9
    /// Up to this many days away, a set can keep its weight (see `layoffMaxCut`).
    var shortLayoffDays = 28
    /// A bigger cut than this is too much after a short break: 20 to 15 lb dumbbells is 25%.
    var layoffMaxCut = 0.15
    var backOffFactor = 0.9
}

enum Progression {

    /// `start` is where the weight stack's numbers begin (2.5 on a 2.5, 7.5, 12.5 … stack), 0 for most equipment.
    static func suggest(sessions: [Session], range: ClosedRange<Int>, increment: Double, start: Double = 0,
                        starterWeight: Double, bodyweight: Bool, timed: Bool = false, assisted: Bool = false,
                        setCount: Int? = nil, now: Date = Date(),
                        config: ProgressionConfig = ProgressionConfig()) -> Suggestion {
        var suggestion = base(sessions: sessions, range: range, increment: increment, start: start, starterWeight: starterWeight,
                              bodyweight: bodyweight, timed: timed, assisted: assisted, setCount: setCount, now: now, config: config)
        if let setCount, setCount > 0, !suggestion.targets.isEmpty {
            var targets = Array(suggestion.targets.prefix(setCount))
            while targets.count < setCount, var next = targets.last {
                next.lastWeight = nil
                next.lastReps = nil
                targets.append(next)
            }
            suggestion.targets = targets
        }
        for i in suggestion.targets.indices {
            suggestion.targets[i].assisted = assisted
            suggestion.targets[i].timed = timed
        }
        return suggestion
    }

    private static func base(sessions: [Session], range: ClosedRange<Int>, increment: Double, start: Double, starterWeight: Double,
                             bodyweight: Bool, timed: Bool, assisted: Bool, setCount: Int?, now: Date, config: ProgressionConfig) -> Suggestion {
        let low = range.lowerBound, high = range.upperBound
        // One or more steps harder. On assisted machines that means less help, never below none.
        func harder(_ weight: Double, steps: Double = 1) -> Double {
            assisted ? max(0, roundTo(weight - increment * steps, increment, start: start))
                     : roundTo(weight + increment * steps, increment, start: start)
        }
        // About 10% easier. On assisted machines that means more help.
        func easier(_ weight: Double, factor: Double) -> Double {
            assisted ? helped(weight, factor: factor, increment: increment, start: start)
                     : reduced(weight, factor: factor, increment: increment, start: start)
        }
        // Holds like the plank are counted in seconds and grow 5 seconds at a time.
        let unit = timed ? "seconds" : "reps"
        let step = timed ? 5 : 1

        guard let last = sessions.first, !last.sets.isEmpty else {
            var weight = bodyweight ? 0 : roundTo(starterWeight, increment, start: start)
            // A small starting guess can round to nothing on big steps: start on the lightest real weight instead.
            if !bodyweight, starterWeight > 0, weight <= 0, increment > 0 {
                let offset = StackGrid.offset(step: increment, start: start)
                weight = offset > 0 ? offset : increment
            }
            let targets = Array(repeating: SetTarget(weight: weight, reps: low), count: 3)
            let text = assisted
                ? "Start with \(Fmt.lb(weight)) of assistance. More help makes each rep easier."
                : timed && bodyweight
                ? "First time logging this. Hold for \(low) seconds with good form."
                : bodyweight
                ? "First time logging this. Aim for \(low) clean reps per set."
                : "First time on this equipment. \(Fmt.lb(weight)) is a light starting guess: adjust until \(low) to \(high) \(unit) feels challenging."
            return Suggestion(kind: .firstTime, targets: targets, explanation: text)
        }

        // Body weight moves count as weighted once you hold a plate or dumbbell.
        let weightless = last.topWeight == 0
        let days = daysBetween(last.date, now)

        // What the text talks about: only sets in today's workout (a quick day has fewer).
        let shown = min(setCount.map { max($0, 1) } ?? last.sets.count, last.sets.count)
        func heaviest(_ targets: [SetTarget]) -> Double { targets.prefix(shown).map(\.weight).max() ?? 0 }

        // Layoff: ease back in.
        if days >= config.layoffDays {
            let targets = last.sets.map { set -> SetTarget in
                var weight = weightless ? set.weight : easier(set.weight, factor: config.layoffFactor)
                var reps = clamp(set.reps, low, high)
                if !weightless, days <= config.shortLayoffDays, set.weight > 0, set.effort != .failed {
                    if set.reps >= high {
                        weight = set.weight
                    } else if !assisted, set.reps >= low, (set.weight - weight) / set.weight > config.layoffMaxCut {
                        // The next weight down is a big drop: keep the weight and ease the reps instead.
                        weight = set.weight
                        reps = low
                    }
                }
                return SetTarget(weight: weight, reps: reps, lastWeight: set.weight, lastReps: set.reps)
            }
            let kept = targets.prefix(shown).filter { $0.weight == $0.lastWeight }.count
            let text = weightless
                ? "It has been \(days) days. Ease back in: match what you did last time."
                : kept == shown
                ? "It has been \(days) days, so today keeps last time's \(assisted ? "assistance" : "weights") with no extra \(unit) to chase."
                : kept > 0
                ? "It has been \(days) days, so some sets start \(assisted ? "with more help" : "lighter") today. Sets that were strong last time, or where one step is a big change, stay the same."
                : assisted
                ? "It has been \(days) days, so today starts with a little more help, \(Fmt.lb(heaviest(targets))). You will be back quickly."
                : "It has been \(days) days, so today starts about 10% lighter at \(Fmt.lb(heaviest(targets))). You will be back up quickly."
            return Suggestion(kind: .layoff, targets: targets, explanation: text)
        }

        if weightless && last.sets.contains(where: { $0.effort == .failed }) {
            let targets = last.sets.map { SetTarget(weight: $0.weight, reps: $0.reps, lastWeight: $0.weight, lastReps: $0.reps) }
            return Suggestion(kind: .hold, targets: targets, explanation: "You marked a set as failed. Match last time before adding more.")
        }

        // Body weight moves progress by reps only.
        if weightless {
            let targets = last.sets.map { SetTarget(weight: $0.weight, reps: $0.reps + step, lastWeight: $0.weight, lastReps: $0.reps) }
            let topped = bodyweight && last.sets.allSatisfy({ $0.reps >= high })
            let text = timed
                ? (topped ? "You held \(high) seconds on every set. Add 5 more, or try a harder plank."
                          : "Hold 5 seconds longer on each set than last time.")
                : topped
                ? "You hit \(high) reps on every set. Aim for one more, or hold a plate and tap + to add its weight."
                : "Body weight move: aim for one more rep on each set than last time."
            return Suggestion(kind: .progress, targets: targets, explanation: text)
        }

        let mixed = Set(last.sets.map(\.weight)).count > 1
        // On a ladder, a failed set or a single easy one only changes its own target (see below).
        let judgedAlone = mixed && (last.sets.contains { $0.effort == .failed }
            || (last.sets.contains { $0.effort == .easy } && !last.sets.allSatisfy { $0.effort == .easy }))

        // Top of the range on every set: go up one step.
        if !judgedAlone, last.sets.allSatisfy({ $0.reps >= high }) {
            // You marked a set as failed: make this weight solid before moving on.
            if last.sets.contains(where: { $0.effort == .failed }) {
                let targets = last.sets.map { SetTarget(weight: $0.weight, reps: high, lastWeight: $0.weight, lastReps: $0.reps) }
                return Suggestion(kind: .hold, targets: targets,
                                  explanation: "You reached \(high) reps but marked a set as failed, so today stays at \(Fmt.lb(last.topWeight)). Get \(high) clean reps on every set to move up.")
            }
            // Every set marked easy: two steps instead of one.
            let steps = last.sets.allSatisfy({ $0.effort == .easy }) ? 2.0 : 1.0
            let targets = last.sets.map {
                SetTarget(weight: harder($0.weight, steps: steps), reps: low, lastWeight: $0.weight, lastReps: $0.reps)
            }
            let newTop = heaviest(targets)
            let why = assisted
                ? "You hit \(high) reps on every set last time, so today has less help: \(Fmt.lb(newTop))."
                : steps > 1
                ? "You hit \(high) reps on every set last time and marked them all easy, so today jumps two steps to \(Fmt.lb(newTop))."
                : "You hit \(high) reps on every set last time, so today moves up to \(Fmt.lb(newTop))."
            return Suggestion(kind: .increase, targets: targets, explanation: why + " Aim for \(low) or more.")
        }

        let sameWeight = timed ? "Same weight. Add five seconds where you can, up to \(high) seconds."
            : assisted ? "Keep the same assistance. Reach \(high) clean reps on each set to reduce the help."
            : "Same weight as last time. Add a rep where you can: \(high) on every set earns the next weight up."

        // A different weight on each set (say 20, 25, 30), today or last time: judge each set against itself,
        // so one that reached the top goes up and one that fell short twice backs off without the others.
        if mixed || (sessions.count > 1 && Set(sessions[1].sets.map(\.weight)).count > 1) {
            var up: [SetRecord] = [], down: [SetRecord] = [], stalled = 0
            let targets = last.sets.enumerated().map { index, set -> SetTarget in
                // The same set in the sessions before, while it was on this weight.
                var earlier: [SetRecord] = []
                for session in sessions.dropFirst().prefix(2) {
                    guard session.sets.indices.contains(index), session.sets[index].weight == set.weight else { break }
                    earlier.append(session.sets[index])
                }
                var weight = set.weight
                var reps = clamp(set.reps + step, low, high)
                if mixed, set.reps >= high, set.effort != .failed, set.weight > 0 {
                    weight = harder(set.weight, steps: set.effort == .easy ? 2 : 1)
                    reps = low
                    if index < shown { up.append(set) }
                } else if set.weight > 0, set.reps < low, let before = earlier.first, before.reps < low {
                    weight = easier(set.weight, factor: config.backOffFactor)
                    reps = clamp(set.reps + 2, low, high)
                    // Already on the lightest weight: it cannot drop, only rebuild its reps.
                    if index < shown, weight != set.weight { down.append(set) }
                } else if set.effort == .failed {
                    reps = clamp(set.reps, low, high)
                } else if set.reps >= low, earlier.count == 2, set.reps <= earlier[0].reps, earlier[0].reps <= earlier[1].reps {
                    reps = clamp(set.reps, low, high)
                    if index < shown { stalled += 1 }
                }
                return SetTarget(weight: weight, reps: reps, lastWeight: set.weight, lastReps: set.reps)
            }
            func named(_ sets: [SetRecord]) -> String {
                sets.count == 1 ? "The set at \(Fmt.lb(sets[0].weight))" : "\(sets.count) sets"
            }
            let lead = mixed ? "Your sets use different weights, so each one is judged by itself. " : ""
            let raised = "\(named(up)) reached \(high) \(unit) last time and \(up.count == 1 ? "moves" : "move") \(assisted ? "to less help" : "up")."
            let eased = "\(named(down)) fell under \(low) \(unit) twice in a row and \(down.count == 1 ? "gets" : "get") \(assisted ? "a little more help" : "lighter") to rebuild."
            if !up.isEmpty {
                return Suggestion(kind: .increase, targets: targets,
                                  explanation: lead + raised + (!down.isEmpty ? " " + eased : up.count < shown ? " The rest wait until they get there too." : ""))
            }
            if !down.isEmpty {
                return Suggestion(kind: .backOff, targets: targets,
                                  explanation: lead + eased + (down.count < shown ? " The rest carry on as they were." : ""))
            }
            if stalled == shown {
                return Suggestion(kind: .hold, targets: targets,
                                  explanation: "Two sessions without progress on any set. Hold here today: match last time with clean reps before pushing on.")
            }
            if mixed {
                return Suggestion(kind: .progress, targets: targets,
                                  explanation: lead + "Same weights as last time. A clean set of \(high) \(unit) \(assisted ? "gets less help" : "goes up") next time.")
            }
            return Suggestion(kind: .progress, targets: targets, explanation: sameWeight)
        }

        // Two misses in a row: hold, or back off if reps fell under the range.
        if missStreak(sessions, low: low) >= 2 {
            if last.sets.contains(where: { $0.reps < low }) {
                let targets = last.sets.map { set -> SetTarget in
                    let weight = easier(set.weight, factor: config.backOffFactor)
                    return SetTarget(weight: weight, reps: clamp(set.reps + 2, low, high), lastWeight: set.weight, lastReps: set.reps)
                }
                let newTop = heaviest(targets)
                return Suggestion(kind: .backOff, targets: targets,
                                  explanation: newTop == last.topWeight
                                  ? "Two tough sessions in a row with reps under \(low). \(Fmt.lb(newTop)) is already the lightest step, so stay here and rebuild your \(unit)."
                                  : assisted
                                  ? "Two tough sessions in a row at \(Fmt.lb(last.topWeight)), with reps under \(low). A little more help, \(Fmt.lb(newTop)), to rebuild, then less again."
                                  : "Two tough sessions in a row at \(Fmt.lb(last.topWeight)), with reps under \(low). Dropping to \(Fmt.lb(newTop)) to rebuild, then climbing again.")
            }
            let targets = last.sets.map { SetTarget(weight: $0.weight, reps: $0.reps, lastWeight: $0.weight, lastReps: $0.reps) }
            return Suggestion(kind: .hold, targets: targets,
                              explanation: "Two sessions without progress at \(Fmt.lb(last.topWeight)). Hold here today: match last time with clean reps before pushing on.")
        }

        // Normal case: same weight, one more rep.
        let targets = last.sets.map {
            SetTarget(weight: $0.weight, reps: clamp($0.reps + step, low, high), lastWeight: $0.weight, lastReps: $0.reps)
        }
        return Suggestion(kind: .progress, targets: targets, explanation: sameWeight)
    }

    /// How many of the most recent sessions (up to 2) were "misses".
    /// A miss: any set under the bottom of the range, or no more total reps than the session before at the same weight.
    static func missStreak(_ sessions: [Session], low: Int) -> Int {
        var streak = 0
        for i in 0..<min(2, sessions.count) {
            let session = sessions[i]
            var miss = session.sets.contains { $0.reps < low }
            if !miss, i + 1 < sessions.count {
                let previous = sessions[i + 1]
                // A set that changed weight since is not a repeat of the session before.
                let sameWeights = zip(session.sets, previous.sets).allSatisfy { abs($0.weight - $1.weight) < 0.01 }
                miss = sameWeights && abs(session.topWeight - previous.topWeight) < 0.01 && session.totalReps <= previous.totalReps
            }
            if miss { streak += 1 } else { break }
        }
        return streak
    }

    /// Shown while logging: what earns the next step up.
    static func lookAhead(weight: Double, range: ClosedRange<Int>, increment: Double, start: Double = 0, bodyweight: Bool) -> String {
        if weight <= 0 { return "Beat last time by one rep per set." }
        return "Get \(range.upperBound) on every set and next time moves up to \(Fmt.lb(roundTo(weight + increment, increment, start: start)))."
    }

    // MARK: helpers

    /// Weight for a set still to come after another set is logged, or nil to leave it alone.
    /// A set you have not touched follows the last weight you logged: straight from the plan when you logged
    /// something other than planned, and again when it only holds the weight of the set before (`previous`).
    static func weightToCarry(logged: Double, planned: Double, previous: Double?,
                              next: Double, nextPlanned: Double) -> Double? {
        let untouched = next == nextPlanned
        let follows = untouched ? logged != planned : next == previous
        return follows && next != logged ? logged : nil
    }

    /// What an untouched set planned at `planned` weighs after `logged` (the sets before it, in order).
    static func weightFollowing(_ logged: [(weight: Double, planned: Double)], planned: Double) -> Double {
        var weight = planned
        var previous: Double?
        for set in logged {
            weight = weightToCarry(logged: set.weight, planned: set.planned, previous: previous,
                                   next: weight, nextPlanned: planned) ?? weight
            previous = set.weight
        }
        return weight
    }

    /// Weight for the sets still to come after one is logged mid-workout, or nil to leave them alone.
    /// Reaching the top of the rep range (not only going past it) means the weight is light enough
    /// to offer one optional step on the next set.
    static func weightAfterTopSet(weight: Double, reps: Int, repHigh: Int, increment: Double,
                                  start: Double = 0, isBodyweight: Bool = false, assisted: Bool = false) -> Double? {
        guard weight > 0, !isBodyweight, increment > 0, reps >= repHigh else { return nil }
        // Assisted machines: the number is help, so the step forward is less of it.
        if assisted { return max(0, roundTo(weight - increment, increment, start: start)) }
        return roundTo(weight + increment, increment, start: start)
    }

    /// The nearest real weight: a multiple of `increment`, or on a stack that starts at `start`, `start` plus a multiple.
    static func roundTo(_ value: Double, _ increment: Double, start: Double = 0) -> Double {
        StackGrid.nearest(value, step: increment, start: start)
    }

    /// About `factor` of the weight, rounded to the nearest real step, and always at least one step lighter.
    /// Rounding to the nearest step (not down) keeps a 10% cut near 10% on machines with big steps:
    /// 130 lb on 10 lb steps becomes 120, not 110.
    static func reduced(_ weight: Double, factor: Double, increment: Double, start: Double = 0) -> Double {
        guard weight > 0, increment > 0 else { return weight }
        let rounded = StackGrid.nearest(weight * factor, step: increment, start: start)
        let atLeastOneStepDown = min(rounded, weight - increment)
        let offset = StackGrid.offset(step: increment, start: start)
        let lightest = offset > 0 ? offset : increment
        return max(min(lightest, weight), atLeastOneStepDown)
    }

    /// Assisted machines: about 10% more help (the weight divided by `factor`), at least one step more.
    static func helped(_ weight: Double, factor: Double, increment: Double, start: Double = 0) -> Double {
        guard weight > 0, increment > 0, factor > 0 else { return weight }
        let rounded = StackGrid.nearest(weight / factor, step: increment, start: start)
        return max(rounded, StackGrid.nearest(weight + increment, step: increment, start: start))
    }

    static func daysBetween(_ from: Date, _ to: Date) -> Int {
        max(0, Int(to.timeIntervalSince(from) / 86_400))
    }

    private static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int { min(max(value, low), high) }
}
