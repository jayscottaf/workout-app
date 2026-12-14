import XCTest
@testable import WorkoutCore

/// Coach nudges: when they come, how they back off, and what they say.
final class CoachTests: XCTestCase {
    /// Monday 2026-11-16, noon UTC.
    private let now = Date(timeIntervalSince1970: 1_794_830_400)
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    override func setUp() { Units.current = .lb }

    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func context(_ change: (inout Coach.Context) -> Void = { _ in }) -> Coach.Context {
        var c = Coach.Context(nextDay: "Back & biceps", record: nil, lastLift: nil, daysOff: 3,
                              thisMonth: 0, bestMonth: 0, quickCount: 4)
        change(&c)
        return c
    }

    // MARK: when

    func testUsualGapFollowsYourRhythm() {
        XCTAssertEqual(Coach.usualGap(trainingDays: [ago(0), ago(2)], calendar: calendar), 2, "too little to go on")
        XCTAssertEqual(Coach.usualGap(trainingDays: [ago(0), ago(2), ago(4), ago(6), ago(9)], calendar: calendar), 2)
        XCTAssertEqual(Coach.usualGap(trainingDays: [ago(0), ago(1), ago(2), ago(3)], calendar: calendar), 1)
        XCTAssertEqual(Coach.usualGap(trainingDays: [ago(0), ago(7), ago(14), ago(21)], calendar: calendar), 4, "capped")
        // Two workouts on one day are one training day.
        XCTAssertEqual(Coach.usualGap(trainingDays: [ago(0), ago(0.1), ago(3), ago(6)], calendar: calendar), 3)
    }

    func testFirstNudgeComesAfterOneMissedDayThenSpacesOut() {
        let last = at(16, 8, 0) // trained Monday morning, usually every 2 days
        let nudges = Coach.nudges(lastTrained: last, usualGap: 2, quietLevel: 0, minuteOfDay: 17 * 60 + 30, calendar: calendar)
        XCTAssertEqual(nudges.map(\.date), [at(19, 17, 30), at(21, 17, 30), at(24, 17, 30)])
        XCTAssertEqual(nudges.map(\.step), [0, 1, 2])
        let days = Set(nudges.map { calendar.startOfDay(for: $0.date) })
        XCTAssertEqual(days.count, nudges.count, "never more than one a day")
        XCTAssertTrue(Coach.nudges(lastTrained: nil, usualGap: 2, quietLevel: 0, minuteOfDay: 600, calendar: calendar).isEmpty)
    }

    func testIgnoredNudgesComeLaterAndFewer() {
        let last = at(16, 8, 0)
        let quiet1 = Coach.nudges(lastTrained: last, usualGap: 2, quietLevel: 1, minuteOfDay: 17 * 60 + 30, calendar: calendar)
        XCTAssertEqual(quiet1.map(\.date), [at(20, 17, 30), at(22, 17, 30)])
        let quiet2 = Coach.nudges(lastTrained: last, usualGap: 2, quietLevel: 2, minuteOfDay: 17 * 60 + 30, calendar: calendar)
        XCTAssertEqual(quiet2.map(\.date), [at(21, 17, 30)])
        let beyond = Coach.nudges(lastTrained: last, usualGap: 2, quietLevel: 9, minuteOfDay: 17 * 60 + 30, calendar: calendar)
        XCTAssertEqual(beyond, quiet2, "there is always at least one")
    }

    func testBackOffLearnsFromHowNudgesWent() {
        let sent = [at(19, 17, 30), at(21, 17, 30), at(24, 17, 30)]
        XCTAssertEqual(Coach.quietLevel(current: 0, sent: [], tapped: false, returnedAt: at(18, 9, 0)), 0, "trained before any nudge")
        XCTAssertEqual(Coach.quietLevel(current: 1, sent: [sent[0]], tapped: true, returnedAt: at(25, 9, 0)), 0, "opened one")
        XCTAssertEqual(Coach.quietLevel(current: 1, sent: [sent[0]], tapped: false, returnedAt: at(20, 18, 0)), 0, "trained the next day")
        XCTAssertEqual(Coach.quietLevel(current: 0, sent: sent, tapped: false, returnedAt: at(30, 9, 0)), 1, "all ignored")
        XCTAssertEqual(Coach.quietLevel(current: 2, sent: [at(21, 17, 30)], tapped: false, returnedAt: at(30, 9, 0)), 2, "stays at the quietest")
    }

    // MARK: what

    func testRecordFromTheLastTimeYouDidThatDay() {
        let back = WorkoutRecord(date: ago(5), day: .backBiceps, gymID: nil, entries: [
            EntryRecord(exerciseID: "lat_pulldown", historyKey: "lat_pulldown", slotID: nil,
                        sets: [SetRecord(weight: 140, reps: 10, isPR: true), SetRecord(weight: 140, reps: 8)]),
            EntryRecord(exerciseID: "cable_row", historyKey: "cable_row", slotID: nil, sets: [SetRecord(weight: 120, reps: 9)]),
        ])
        let chest = WorkoutRecord(date: ago(3), day: .chestTriceps, gymID: nil, entries: [
            EntryRecord(exerciseID: "db_bench", historyKey: "db_bench", slotID: nil, sets: [SetRecord(weight: 60, reps: 10, isPR: true)]),
        ])
        let c = Coach.context(history: History([back, chest]), nextDay: .backBiceps, lastTrained: ago(3), at: now, calendar: calendar)
        XCTAssertEqual(c.record, Coach.LiftSet(exercise: "Lat pulldown", weight: 140, reps: 10))
        XCTAssertEqual(c.lastLift, Coach.LiftSet(exercise: "Lat pulldown", weight: 140, reps: 10))
        XCTAssertEqual(c.daysOff, 3)
        XCTAssertEqual(c.quickCount, 4)

        let message = Coach.message(step: 0, rotation: 0, context: c)
        XCTAssertEqual(message.title, "Back & biceps is up next")
        XCTAssertEqual(message.body, "Last Back & biceps workout you set a record on Lat pulldown: 140 lb × 10. Your next target is ready.")
    }

    func testMessagesTakeTurnsBetweenPersonalAndEncouragement() {
        let c = context { $0.lastLift = Coach.LiftSet(exercise: "Lat pulldown", weight: 140, reps: 10) }
        let personal = Coach.personalMessages(c)
        XCTAssertEqual(personal.count, 2, "last time and the 20-minute version")
        XCTAssertEqual(Coach.message(step: 0, rotation: 0, context: c), personal[0])
        XCTAssertEqual(Coach.message(step: 2, rotation: 0, context: c), personal[1])
        XCTAssertFalse(personal.contains(Coach.message(step: 1, rotation: 0, context: c)), "the middle nudge is a short line")
        XCTAssertNotEqual(Coach.message(step: 0, rotation: 0, context: c), Coach.message(step: 0, rotation: 1, context: c),
                          "the next break starts somewhere else")
        XCTAssertEqual(personal[0].body, "Last time: Lat pulldown, 140 lb × 10. See today’s plan when you’re ready.")
        XCTAssertEqual(personal[1].body, "The 20-minute Back & biceps still counts. 4 exercises, in and out.")
        XCTAssertTrue(personal[1].quick, "opening it offers the 20-minute version")
        XCTAssertFalse(personal[0].quick)
    }

    func testEveryLineReadsWell() {
        for index in 0..<40 {
            let message = Coach.line(index: index, context: context())
            XCTAssertFalse(message.title.contains("{") || message.body.contains("{"), message.body)
            XCTAssertFalse(message.body.isEmpty)
        }
        let recovery = (0..<40).map { Coach.line(index: $0, context: context()).body }
        XCTAssertTrue(recovery.contains("3 days off is plenty of recovery. Back & biceps is ready when you are."))
    }

    func testStreakIsMentionedOnlyWhenOneWorkoutKeepsItGoing() {
        let close = context { $0.streakWeeks = 6; $0.neededThisWeek = 1 }
        XCTAssertTrue(Coach.personalMessages(close).contains(Coach.Message(
            title: "6 weeks in a row", body: "One more workout this week keeps your 6-week streak going. Back & biceps is up next.")))
        for far in [context { $0.streakWeeks = 6; $0.neededThisWeek = 2 }, context { $0.streakWeeks = 1; $0.neededThisWeek = 1 },
                    context { $0.streakWeeks = 0; $0.neededThisWeek = 0 }] {
            XCTAssertFalse(Coach.personalMessages(far).contains { $0.body.contains("streak") })
        }

        // Built from history: two goal weeks behind you and two workouts so far this week, Wednesday.
        let dates = [ago(14), ago(12), ago(10), ago(7), ago(5), ago(3), ago(0), now.addingTimeInterval(3600)]
        let history = History(dates.map { WorkoutRecord(date: $0, day: nil, gymID: nil, entries: []) })
        let wednesday = now.addingTimeInterval(2 * 86_400)
        let c = Coach.context(history: history, nextDay: .backBiceps, lastTrained: dates.last!, at: wednesday,
                              weeklyGoal: 3, calendar: calendar)
        XCTAssertEqual(c.streakWeeks, 2)
        XCTAssertEqual(c.neededThisWeek, 1)
    }

    func testMonthMessages() {
        let ties = context { $0.thisMonth = 9; $0.bestMonth = 10 }
        XCTAssertTrue(Coach.personalMessages(ties).contains { $0.body.hasPrefix("One more ties your best month.") })
        let beats = context { $0.thisMonth = 10; $0.bestMonth = 10 }
        XCTAssertTrue(Coach.personalMessages(beats).contains { $0.body.hasPrefix("One more makes this your best month yet.") })
        let early = context { $0.thisMonth = 2; $0.bestMonth = 3 }
        XCTAssertFalse(Coach.personalMessages(early).contains { $0.title.contains("this month") })
    }
}

final class BestStreakTests: XCTestCase {
    func testBestStreakIsWhatsLeftToBeat() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        let now = Date(timeIntervalSince1970: 1_794_830_400) // Monday
        func ago(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }
        // Three goal weeks in October, a missed week, then the last two weeks.
        let dates = [42, 40, 38, 35, 33, 31, 28, 26, 24, 14, 12, 10, 7, 5, 3].map { ago(Double($0)) }
        let status = Streak.status(dates: dates, goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(status.streak, 2)
        XCTAssertEqual(status.best, 3)
        let fresh = Streak.status(dates: [ago(7), ago(5), ago(3)], goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(fresh.best, 1)
        XCTAssertEqual(fresh.best, fresh.streak, "nothing older to beat")
    }
}
