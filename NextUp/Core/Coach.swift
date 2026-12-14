import Foundation

// Coach nudges: an occasional, encouraging notification when you have gone a little longer than usual
// without training. Opt-in, at most one a day, and they space out and then stop if you ignore them.
// This file decides when and what to send. CoachNotifications (Services) schedules them on the phone.

enum Coach {

    // MARK: when

    /// Days after the first nudge of a break that the others come: the first on the due day,
    /// the next two days later, the last three days after that. Then nothing until you train again.
    static let ladder = [0, 2, 5]
    /// How far nudges back off when they keep being ignored. Each level starts a day later and sends one fewer.
    static let maxQuietLevel = 2

    struct Nudge: Equatable {
        var date: Date
        /// 0 for the first nudge of a break, 1 for the second, and so on.
        var step: Int
    }

    /// Your usual gap in days between training days (lifting or cardio): the middle value of the last ten gaps,
    /// kept between 1 and 4. Two days until there are three training days to go on.
    static func usualGap(trainingDays: [Date], calendar: Calendar = .current) -> Int {
        let days = Array(Set(trainingDays.map { calendar.startOfDay(for: $0) })).sorted(by: >).prefix(11)
        guard days.count >= 3 else { return 2 }
        let ordered = Array(days)
        let gaps = zip(ordered, ordered.dropFirst())
            .map { newer, older in calendar.dateComponents([.day], from: older, to: newer).day ?? 1 }
            .sorted()
        return min(4, max(1, gaps[gaps.count / 2]))
    }

    /// Every nudge of the break that started with the training day `lastTrained`, past ones included.
    /// The first comes the day after you would usually have trained again (one missed day), at the time
    /// you picked. `quietLevel` pushes it later and sends fewer when earlier nudges were ignored.
    static func nudges(lastTrained: Date?, usualGap: Int, quietLevel: Int, minuteOfDay: Int,
                       calendar: Calendar = .current) -> [Nudge] {
        guard let lastTrained else { return [] }
        let start = calendar.startOfDay(for: lastTrained)
        let level = min(max(quietLevel, 0), maxQuietLevel)
        let firstDay = max(1, usualGap) + 1 + level
        let minute = min(max(minuteOfDay, 0), 24 * 60 - 1)
        return ladder.prefix(ladder.count - level).enumerated().compactMap { step, offset in
            guard let day = calendar.date(byAdding: .day, value: firstDay + offset, to: start),
                  let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
            else { return nil }
            return Nudge(date: date, step: step)
        }
    }

    /// After you train again: did the nudges of the break that just ended help?
    /// Opening one, or training within two days of the last one, eases off the back-off.
    /// Letting every one go by without training makes the next break's nudges later and fewer.
    static func quietLevel(current: Int, sent: [Date], tapped: Bool, returnedAt: Date) -> Int {
        let current = min(max(current, 0), maxQuietLevel)
        guard let last = sent.max() else { return current }
        if tapped || returnedAt.timeIntervalSince(last) <= 2 * 86_400 { return max(0, current - 1) }
        let ladderLength = ladder.count - current
        return sent.count >= ladderLength ? min(maxQuietLevel, current + 1) : current
    }

    // MARK: what

    struct LiftSet: Equatable {
        var exercise: String
        var weight: Double
        var reps: Int
    }

    /// What a nudge can talk about, as it will be on the day it arrives.
    struct Context: Equatable {
        /// "Back & biceps"
        var nextDay: String
        /// Your best record set the last time you did that day.
        var record: LiftSet?
        /// The top set of that day's first exercise last time.
        var lastLift: LiftSet?
        /// Days since you last trained, on the day the nudge arrives.
        var daysOff: Int
        /// Workouts so far in the month the nudge arrives, and the most in any earlier month.
        var thisMonth: Int
        var bestMonth: Int
        /// Exercises in the 20-minute version of the next day.
        var quickCount: Int
        /// Weeks in a row you reached your weekly goal before this one, and workouts still needed this week.
        /// 0 when this week's goal is already reached.
        var streakWeeks: Int = 0
        var neededThisWeek: Int = 0
    }

    struct Message: Equatable {
        var title: String
        var body: String
        /// Suggests the 20-minute version, so the app offers that when you open the nudge.
        var quick = false
    }

    /// `cardioDates` count toward the weekly goal (leave empty when cardio doesn't count), as on the Today screen.
    static func context(history: History, nextDay: DayType, lastTrained: Date, at date: Date,
                        cardioDates: [Date] = [], weeklyGoal: Int = 3, calendar: Calendar = .current) -> Context {
        let lastSameDay = history.workouts.first { $0.day?.id == nextDay.id }
        var record: LiftSet?
        var lastLift: LiftSet?
        if let workout = lastSameDay {
            // A notification cannot infer an available increment or tomorrow's target.
            let comparable = workout.entries.filter {
                guard let exercise = ExerciseCatalog.exercise($0.exerciseID) else { return false }
                return !exercise.isAssisted && !exercise.isTimed
            }
            let records = comparable.flatMap { entry in
                entry.sets.filter { $0.isPR && $0.reps > 0 }.map { (entry.exerciseID, $0) }
            }
            if let best = records.max(by: { Stats.e1RM(weight: $0.1.weight, reps: $0.1.reps) < Stats.e1RM(weight: $1.1.weight, reps: $1.1.reps) }),
               let name = ExerciseCatalog.exercise(best.0)?.name {
                record = LiftSet(exercise: name, weight: best.1.weight, reps: best.1.reps)
            }
            if let entry = comparable.first(where: { !$0.sets.isEmpty }),
               let name = ExerciseCatalog.exercise(entry.exerciseID)?.name,
               let top = entry.sets.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }), top.reps > 0 {
                lastLift = LiftSet(exercise: name, weight: top.weight, reps: top.reps)
            }
        }
        let daysOff = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastTrained),
                                              to: calendar.startOfDay(for: date)).day ?? 0
        var perMonth: [Date: Int] = [:]
        for workout in history.workouts {
            if let month = calendar.dateInterval(of: .month, for: workout.date)?.start { perMonth[month, default: 0] += 1 }
        }
        let month = calendar.dateInterval(of: .month, for: date)?.start
        let thisMonth = month.flatMap { perMonth[$0] } ?? 0
        let bestMonth = perMonth.filter { $0.key < (month ?? .distantFuture) }.values.max() ?? 0
        // The weekly streak as it will stand on the day the nudge arrives (workouts after now aren't known yet).
        let week = Streak.status(dates: history.workouts.map(\.date).filter { $0 <= date },
                                 cardioDates: cardioDates.filter { $0 <= date }, goal: weeklyGoal, now: date, calendar: calendar)
        return Context(nextDay: nextDay.title, record: record, lastLift: lastLift, daysOff: max(0, daysOff),
                       thisMonth: thisMonth, bestMonth: bestMonth, quickCount: nextDay.quickSlotIndexes.count,
                       streakWeeks: week.goalReached ? 0 : week.streak, neededThisWeek: week.remaining)
    }

    /// Short lines of encouragement, written for this app. `{day}` becomes the next day in your routine.
    static let lines = [
        "You don't have to feel like it. You just have to show up.",
        "One workout won't change everything. But it'll change today.",
        "The hardest rep is walking through the door.",
        "You've never finished a workout and wished you'd skipped it.",
        "Warm up, do one set, then decide. You'll usually keep going.",
        "Strong is built on ordinary days like today.",
        "Momentum is easier to keep than to restart. {day} is ready when you are.",
        "Small sessions still count. Twenty minutes beats zero.",
        "Future you is going to be glad you went.",
        "One good session turns a slump back into a streak.",
    ]

    static let lineTitles = ["{day} is up next", "Ready for {day}?", "{day} today?"]

    /// The nudge for `step` of a break. Even steps are about you (a record to beat, last time's numbers,
    /// your month, the 20-minute version); odd steps are a short line of encouragement. `rotation` moves on
    /// after each break so the same message doesn't come twice in a row.
    static func message(step: Int, rotation: Int, context: Context) -> Message {
        let rotation = max(0, rotation)
        if step % 2 == 0 {
            let personal = personalMessages(context)
            if !personal.isEmpty { return personal[(rotation + step / 2) % personal.count] }
        }
        return line(index: rotation * 3 + step, context: context)
    }

    static func line(index: Int, context: Context) -> Message {
        let fill = { (text: String) in text.replacingOccurrences(of: "{day}", with: context.nextDay) }
        let index = max(0, index)
        let title = fill(lineTitles[index % lineTitles.count])
        // One extra turn in the rotation for "3 days off is plenty of recovery".
        let slot = index % (lines.count + 1)
        if slot == lines.count {
            if context.daysOff >= 2 {
                return Message(title: title, body: "\(context.daysOff) days off is plenty of recovery. \(context.nextDay) is ready when you are.")
            }
            return Message(title: title, body: fill(lines[0]))
        }
        return Message(title: title, body: fill(lines[slot]))
    }

    /// The personal messages that have something true to say, in a fixed order.
    static func personalMessages(_ context: Context) -> [Message] {
        let day = context.nextDay
        var result: [Message] = []
        if let record = context.record {
            let body: String
            if record.weight > 0 {
                body = "Last \(day) workout you set a record on \(record.exercise): \(Fmt.lb(record.weight)) × \(record.reps). Your next target is ready."
            } else {
                body = "Last \(day) workout you set a record on \(record.exercise): \(record.reps) reps. Think you can beat it?"
            }
            result.append(Message(title: "\(day) is up next", body: body))
        }
        // Only when it is within easy reach: never a warning that the streak is about to end.
        if context.streakWeeks >= 2, context.neededThisWeek == 1 {
            result.append(Message(title: "\(context.streakWeeks) weeks in a row",
                                  body: "One more workout this week keeps your \(context.streakWeeks)-week streak going. \(day) is up next."))
        }
        if let lift = context.lastLift {
            let set = lift.weight > 0 ? "\(Fmt.lb(lift.weight)) × \(lift.reps)" : "\(lift.reps) reps"
            let ask = "See today’s plan when you’re ready."
            result.append(Message(title: "Ready for \(day)?", body: "Last time: \(lift.exercise), \(set). \(ask)"))
        }
        if context.thisMonth >= 3, context.bestMonth > 0 {
            if context.thisMonth + 1 == context.bestMonth {
                result.append(Message(title: "\(context.thisMonth) workouts this month",
                                      body: "One more ties your best month. \(day) is up next."))
            } else if context.thisMonth == context.bestMonth {
                result.append(Message(title: "\(context.thisMonth) workouts this month",
                                      body: "One more makes this your best month yet. \(day) is up next."))
            }
        }
        if context.quickCount > 0 {
            result.append(Message(title: "Short on time?",
                                  body: "The 20-minute \(day) still counts. \(context.quickCount) exercises, in and out.", quick: true))
        }
        return result
    }
}
