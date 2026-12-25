import XCTest
@testable import WorkoutCore

private let day: TimeInterval = 86_400
private let now = Date(timeIntervalSince1970: 1_794_700_000) // fixed "today" so tests never drift

private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * day) }

private func session(_ daysAgo: Double, _ weight: Double, _ reps: [Int]) -> Session {
    Session(date: ago(daysAgo), sets: reps.map { SetRecord(weight: weight, reps: $0) })
}

private func suggest(_ sessions: [Session], increment: Double = 5, bodyweight: Bool = false, setCount: Int? = nil) -> Suggestion {
    Progression.suggest(sessions: sessions, range: 8...12, increment: increment, starterWeight: 30,
                        bodyweight: bodyweight, setCount: setCount, now: now)
}

private func workout(_ daysAgo: Double, _ dayType: DayType?, gym: UUID? = nil, _ entries: [EntryRecord]) -> WorkoutRecord {
    WorkoutRecord(date: ago(daysAgo), day: dayType, gymID: gym, entries: entries)
}

private func entry(_ id: String, key: String? = nil, slot: String? = nil, _ weight: Double, _ reps: [Int]) -> EntryRecord {
    EntryRecord(exerciseID: id, historyKey: key ?? id, slotID: slot, sets: reps.map { SetRecord(weight: weight, reps: $0) })
}

final class ProgressionTests: XCTestCase {

    func testFirstTimeUsesStarterWeightAndBottomOfRange() {
        let s = suggest([])
        XCTAssertEqual(s.kind, .firstTime)
        XCTAssertEqual(s.targets.count, 3)
        XCTAssertEqual(s.targets[0], SetTarget(weight: 30, reps: 8))
    }

    func testNormalSessionKeepsWeightAndAsksForOneMoreRep() {
        let s = suggest([session(3, 120, [11, 10, 9])])
        XCTAssertEqual(s.kind, .progress)
        XCTAssertEqual(s.targets.map(\.weight), [120, 120, 120])
        XCTAssertEqual(s.targets.map(\.reps), [12, 11, 10])
        XCTAssertEqual(s.targets[1].beatText, "Last time 120 × 10 · beat it with 11")
    }

    func testTopOfRangeOnAllSetsMovesUpOneIncrement() {
        let s = suggest([session(3, 120, [12, 12, 12])])
        XCTAssertEqual(s.kind, .increase)
        XCTAssertEqual(s.targets.map(\.weight), [125, 125, 125])
        XCTAssertEqual(s.targets.map(\.reps), [8, 8, 8])
        XCTAssertTrue(s.explanation.contains("125 lb"))
    }

    func testIncreaseUsesTheEquipmentsRealIncrement() {
        XCTAssertEqual(suggest([session(3, 120, [12, 12, 12])], increment: 10).targets[0].weight, 130)
        XCTAssertEqual(suggest([session(3, 20, [12, 12, 12])], increment: 2.5).targets[0].weight, 22.5)
    }

    func testTopOfRangeOnOnlySomeSetsDoesNotIncrease() {
        let s = suggest([session(3, 120, [12, 12, 11])])
        XCTAssertEqual(s.kind, .progress)
        XCTAssertEqual(s.targets.map(\.reps), [12, 12, 12])
    }

    func testOneStalledSessionIsNotYetAHold() {
        let s = suggest([session(3, 100, [10, 9, 8]), session(6, 100, [10, 9, 8])])
        XCTAssertEqual(s.kind, .progress)
    }

    func testTwoStalledSessionsInRangeHold() {
        let s = suggest([session(3, 100, [10, 9, 8]), session(6, 100, [10, 9, 8]), session(9, 100, [10, 9, 8])])
        XCTAssertEqual(s.kind, .hold)
        XCTAssertEqual(s.targets.map(\.weight), [100, 100, 100])
        XCTAssertEqual(s.targets.map(\.reps), [10, 9, 8])
    }

    func testTwoMissesBelowRangeBackOffAboutTenPercent() {
        let s = suggest([session(3, 100, [8, 7, 6]), session(6, 100, [8, 7, 6]), session(9, 100, [9, 8, 8])])
        XCTAssertEqual(s.kind, .backOff)
        XCTAssertEqual(s.targets.map(\.weight), [90, 90, 90])
        XCTAssertTrue(s.targets.allSatisfy { $0.reps >= 8 })
    }

    func testProgressAfterAMissResetsTheCount() {
        // Newest session improved, so the earlier stall no longer counts.
        let s = suggest([session(3, 100, [11, 9, 8]), session(6, 100, [10, 9, 8]), session(9, 100, [10, 9, 8])])
        XCTAssertEqual(s.kind, .progress)
    }

    func testLayoffStartsAboutTenPercentLighter() {
        let s = suggest([session(16, 120, [10, 10, 9])])
        XCTAssertEqual(s.kind, .layoff)
        XCTAssertEqual(s.targets.map(\.weight), [110, 110, 110]) // 108 rounded to the nearest real 5 lb step
        XCTAssertTrue(s.explanation.contains("16 days"))
    }

    func testLayoffBeatsIncrease() {
        XCTAssertEqual(suggest([session(20, 120, [12, 12, 12])]).kind, .layoff)
    }

    func testThirteenDaysIsNotALayoff() {
        XCTAssertEqual(suggest([session(13, 120, [10, 10, 9])]).kind, .progress)
    }

    func testReducedAlwaysDropsAtLeastOneStepButNeverToZero() {
        XCTAssertEqual(Progression.reduced(20, factor: 0.9, increment: 5), 15)
        XCTAssertEqual(Progression.reduced(5, factor: 0.9, increment: 5), 5)
        XCTAssertEqual(Progression.reduced(100, factor: 0.9, increment: 10), 90)
    }

    func testLayoffCutRoundsToNearestStepNotDown() {
        // 130 × 0.9 = 117: nearest 10 lb step is 120 (rounding down gave 110, a 15% cut).
        XCTAssertEqual(Progression.reduced(130, factor: 0.9, increment: 10), 120)
        XCTAssertEqual(Progression.reduced(140, factor: 0.9, increment: 10), 130)
    }

    func testHintFollowsTheWeightOnScreen() {
        let heavier = SetTarget(weight: 150, reps: 10, lastWeight: 140, lastReps: 11)
        XCTAssertEqual(heavier.beatText, "Up from 140 × 11 · aim for 10 or more")
    }

    func testBodyweightProgressesByRepsOnly() {
        let s = suggest([session(3, 0, [12, 12, 12])], bodyweight: true)
        XCTAssertEqual(s.kind, .progress)
        XCTAssertEqual(s.targets.map(\.weight), [0, 0, 0])
        XCTAssertEqual(s.targets.map(\.reps), [13, 13, 13])
    }

    func testQuickVersionTrimsToTwoSets() {
        XCTAssertEqual(suggest([session(3, 120, [11, 10, 9])], setCount: 2).targets.count, 2)
        XCTAssertEqual(suggest([], setCount: 2).targets.count, 2)
    }

    func testLookAheadNamesTheNextWeight() {
        XCTAssertEqual(Progression.lookAhead(weight: 120, range: 8...12, increment: 5, bodyweight: false),
                       "Get 12 on every set and next time moves up to 125 lb.")
    }
}

final class RotationTests: XCTestCase {

    func testStartsWithChestWhenThereIsNoHistory() {
        XCTAssertEqual(Rotation.nextDay(history: History([])), .chestTriceps)
    }

    func testOffersTheDayAfterTheLastOneHoweverLongAgo() {
        let h = History([workout(30, .chestTriceps, [entry("db_bench", 60, [10])]),
                         workout(12, .backBiceps, [entry("db_curl", 25, [10])])])
        XCTAssertEqual(Rotation.nextDay(history: h), .shouldersLegs)
    }

    func testWrapsAround() {
        let h = History([workout(2, .shouldersLegs, [entry("db_ohp", 40, [10])])])
        XCTAssertEqual(Rotation.nextDay(history: h), .chestTriceps)
    }

    func testAbsOfferedEveryFewDays() {
        XCTAssertTrue(Rotation.absDue(history: History([]), everyDays: 3, now: now))
        let recent = History([workout(1, .backBiceps, [entry("crunch", 0, [20])])])
        XCTAssertFalse(Rotation.absDue(history: recent, everyDays: 3, now: now))
        let old = History([workout(4, .backBiceps, [entry("crunch", 0, [20])])])
        XCTAssertTrue(Rotation.absDue(history: old, everyDays: 3, now: now))
    }
}

final class PlannerTests: XCTestCase {
    private let ironWorks = GymInfo(id: UUID(), name: "Iron Works", equipment: [
        EquipmentInfo(id: UUID(), typeID: "dumbbells", name: "Dumbbells", increment: 5),
        EquipmentInfo(id: UUID(), typeID: "latPulldown", name: "Lat pulldown", increment: 5),
        EquipmentInfo(id: UUID(), typeID: "seatedRow", name: "Seated cable row", increment: 5),
        EquipmentInfo(id: UUID(), typeID: "cable", name: "Cable station", increment: 5),
        EquipmentInfo(id: UUID(), typeID: "pullupBar", name: "Pull-up bar", increment: 5),
    ])
    private let harbor = GymInfo(id: UUID(), name: "Harbor", equipment: [
        EquipmentInfo(id: UUID(), typeID: "dumbbells", name: "Dumbbells", increment: 2.5),
        EquipmentInfo(id: UUID(), typeID: "latPulldown", name: "Lat pulldown", increment: 10),
    ])

    func testMachineHistoryIsSeparatePerGymButFreeWeightsAreShared() {
        let ironPulldown = HistoryKey.make(exerciseID: "lat_pulldown", equipment: ironWorks.equipment[1])
        let harborPulldown = HistoryKey.make(exerciseID: "lat_pulldown", equipment: harbor.equipment[1])
        XCTAssertNotEqual(ironPulldown, harborPulldown)
        XCTAssertEqual(HistoryKey.make(exerciseID: "db_curl", equipment: ironWorks.equipment[0]),
                       HistoryKey.make(exerciseID: "db_curl", equipment: harbor.equipment[0]))

        let h = History([workout(3, .backBiceps, gym: ironWorks.id, [
            entry("lat_pulldown", key: ironPulldown, 120, [10, 10, 9]),
            entry("db_curl", 30, [10, 9, 8]),
        ])])
        let pulldown = ExerciseCatalog.exercise("lat_pulldown")!
        let curl = ExerciseCatalog.exercise("db_curl")!

        // Same machine: picks up where you left off.
        XCTAssertEqual(Planner.planExercise(pulldown, slotID: nil, gym: ironWorks, history: h, now: now).suggestion.targets[0].weight, 120)
        // Different gym's machine: no history, so start light.
        let atHarbor = Planner.planExercise(pulldown, slotID: nil, gym: harbor, history: h, now: now)
        XCTAssertEqual(atHarbor.suggestion.kind, .firstTime)
        XCTAssertEqual(atHarbor.increment, 10)
        // Dumbbells: history follows you, increment comes from this gym's rack.
        let curlAtHarbor = Planner.planExercise(curl, slotID: nil, gym: harbor, history: h, now: now)
        XCTAssertEqual(curlAtHarbor.suggestion.targets[0].weight, 30)
        XCTAssertEqual(curlAtHarbor.increment, 2.5)
    }

    func testPlanOnlyUsesWhatTheGymHas() {
        let plan = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: harbor, history: History([]), now: now)
        XCTAssertFalse(plan.isEmpty)
        for item in plan { XCTAssertTrue(Planner.isAvailable(item.exercise, gym: harbor), item.exercise.name) }
        XCTAssertEqual(Set(plan.map(\.exercise.id)).count, plan.count, "no exercise twice")
        // Harbor has no seated row, so that slot falls back to another row it can do.
        XCTAssertEqual(plan.first { $0.slotID == "backBiceps.1" }?.exercise.pattern, "row")
    }

    func testFullPlanHasSixExercisesAndAbsAddsThree() {
        let full = Planner.plan(day: .chestTriceps, includeAbs: false, quick: false, gym: nil, history: History([]), now: now)
        XCTAssertEqual(full.map(\.exercise.id), DayType.chestTriceps.slots)
        let withAbs = Planner.plan(day: .chestTriceps, includeAbs: true, quick: false, gym: nil, history: History([]), now: now)
        XCTAssertEqual(withAbs.count, 9)
        XCTAssertEqual(withAbs.suffix(3).map(\.exercise.muscle), [.abs, .abs, .abs])
    }

    func testTwentyMinuteVersionFitsInTwentyMinutes() {
        for dayType in DayType.allCases {
            let quick = Planner.plan(day: dayType, includeAbs: false, quick: true, gym: nil, history: History([]), now: now)
            XCTAssertEqual(quick.count, 4)
            XCTAssertTrue(quick.allSatisfy { $0.suggestion.targets.count == 2 })
            XCTAssertEqual(Set(quick.map(\.exercise.muscle.group)), Set(dayType.groups), "covers both muscle groups")
            XCTAssertLessThanOrEqual(Planner.estimateMinutes(quick), 20)
        }
    }

    func testSwapOffersSameMuscleUsingAvailableEquipmentBestFirst() {
        let pulldown = ExerciseCatalog.exercise("lat_pulldown")!
        let options = Planner.swapOptions(for: pulldown, gym: ironWorks, history: History([]))
        XCTAssertEqual(options.first?.exercise.id, "pullup") // same movement, and the gym has a bar
        XCTAssertTrue(options[0].isBestMatch)
        XCTAssertTrue(options.allSatisfy { Planner.isAvailable($0.exercise, gym: ironWorks) })
        XCTAssertFalse(options.contains { $0.exercise.id == "assisted_pullup" }) // gym has no such machine
        XCTAssertTrue(Planner.unavailableSwaps(for: pulldown, gym: ironWorks).contains { $0.id == "assisted_pullup" })
    }

    func testASwapIsRememberedForThatGymOnly() {
        let h = History([workout(3, .backBiceps, gym: ironWorks.id, [entry("pullup", slot: "backBiceps.0", 0, [7, 6, 6])])])
        let atIron = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: ironWorks, history: h, now: now)
        XCTAssertEqual(atIron.first?.exercise.id, "pullup")
        let atHarbor = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: harbor, history: h, now: now)
        XCTAssertEqual(atHarbor.first?.exercise.id, "lat_pulldown")
    }

    func testAnExtraYouDidComesBackOnThatDayAtThatGym() {
        var extra = entry("chest_supported_row", 30, [12, 12])
        extra.isExtra = true
        let h = History([workout(3, .backBiceps, gym: ironWorks.id, [entry("lat_pulldown", slot: "backBiceps.0", 100, [10]), extra])])
        let again = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: ironWorks, history: h, now: now)
        XCTAssertEqual(again.last?.exercise.id, "chest_supported_row")
        XCTAssertEqual(again.last?.isExtra, true)
        XCTAssertNil(again.last?.slotID)
        XCTAssertEqual(again.filter { $0.exercise.id == "chest_supported_row" }.count, 1)
        let otherGym = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: harbor, history: h, now: now)
        XCTAssertFalse(otherGym.contains { $0.isExtra })
        let otherDay = Planner.plan(day: .chestTriceps, includeAbs: false, quick: false, gym: ironWorks, history: h, now: now)
        XCTAssertFalse(otherDay.contains { $0.isExtra })
        let quick = Planner.plan(day: .backBiceps, includeAbs: false, quick: true, gym: ironWorks, history: h, now: now)
        XCTAssertFalse(quick.contains { $0.isExtra })
    }

    func testAnExtraYouSkipOrRemoveStopsComingBack() {
        var extra = entry("chest_supported_row", 30, [12])
        extra.isExtra = true
        var skipped = entry("chest_supported_row", 30, [])
        skipped.isExtra = true
        let h = History([
            workout(10, .backBiceps, gym: ironWorks.id, [entry("lat_pulldown", slot: "backBiceps.0", 100, [10]), extra]),
            workout(3, .backBiceps, gym: ironWorks.id, [entry("lat_pulldown", slot: "backBiceps.0", 100, [10]), skipped]),
        ])
        let next = Planner.plan(day: .backBiceps, includeAbs: false, quick: false, gym: ironWorks, history: h, now: now)
        XCTAssertFalse(next.contains { $0.isExtra })
    }

    func testIdeasPointAtMusclesNotTrainedRecently() {
        let h = History([
            workout(9, .backBiceps, [entry("face_pull", 30, [12]), entry("lat_pulldown", 100, [10])]),
            workout(2, .chestTriceps, [entry("db_bench", 60, [10]), entry("pushdown", 40, [12])]),
        ])
        let todaysPlan: Set<String> = ["db_ohp", "lateral_raise", "leg_press", "leg_curl", "leg_ext", "calf_raise_machine"]
        let ideas = Planner.ideas(history: h, gym: ironWorks, plannedExerciseIDs: todaysPlan, now: now)
        XCTAssertFalse(ideas.isEmpty)
        XCTAssertTrue(ideas.allSatisfy { Planner.isAvailable($0.exercise, gym: ironWorks) })
        XCTAssertFalse(ideas.contains { [.chest, .triceps, .delts, .quads].contains($0.muscle) }, "recent or planned muscles are not suggested")
        let rearDelts = ideas.first { $0.muscle == .rearDelts }
        XCTAssertEqual(rearDelts?.exercise.id, "face_pull")
        XCTAssertEqual(rearDelts?.title, "Rear delts are due")
        XCTAssertEqual(rearDelts?.detail, "Not trained in 9 days · Face pull is here")
    }

    func testNoIdeasBeforeAnyHistory() {
        XCTAssertTrue(Planner.ideas(history: History([]), gym: ironWorks, plannedExerciseIDs: [], now: now).isEmpty)
    }

    func testCatalogIsConsistent() {
        XCTAssertEqual(Set(ExerciseCatalog.all.map(\.id)).count, ExerciseCatalog.all.count)
        for exercise in ExerciseCatalog.all {
            XCTAssertNotNil(EquipmentCatalog.type(exercise.equipment), exercise.id)
            XCTAssertLessThan(exercise.repLow, exercise.repHigh, exercise.id)
        }
        for id in DayType.allCases.flatMap(\.slots) + AbsAddOn.slots { XCTAssertNotNil(ExerciseCatalog.exercise(id), id) }
    }
}

final class StatsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    func testEstimatedStrength() {
        XCTAssertEqual(Stats.e1RM(weight: 100, reps: 1), 100)
        XCTAssertEqual(Stats.e1RM(weight: 100, reps: 10), 133.33, accuracy: 0.01)
    }

    func testRecords() {
        let prior = [SetRecord(weight: 100, reps: 10), SetRecord(weight: 110, reps: 6)]
        XCTAssertNil(Stats.detectPR(weight: 100, reps: 10, prior: []), "first session is never a record")
        XCTAssertEqual(Stats.detectPR(weight: 115, reps: 3, prior: prior), .weight)
        XCTAssertEqual(Stats.detectPR(weight: 100, reps: 11, prior: prior), .strength)
        XCTAssertEqual(Stats.detectPR(weight: 110, reps: 7, prior: prior), .reps)
        XCTAssertNil(Stats.detectPR(weight: 100, reps: 10, prior: prior))
        XCTAssertNil(Stats.detectPR(weight: 90, reps: 10, prior: prior))
    }

    func testWeeklyStreakCountsWeeksNotDays() {
        // "now" is Sunday 2026-11-15 UTC. Weeks start Monday.
        let goal3 = Streak.status(dates: [ago(1), ago(3), ago(8), ago(9), ago(10), ago(15), ago(16), ago(17)],
                                  goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(goal3.thisWeek, 2)
        XCTAssertEqual(goal3.streak, 2, "two full weeks before this one; this week is not finished and does not break it")
        XCTAssertEqual(goal3.remaining, 1)

        let reached = Streak.status(dates: [ago(0), ago(1), ago(3), ago(8), ago(9), ago(10)], goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(reached.streak, 2, "this week counts once the goal is reached")

        let broken = Streak.status(dates: [ago(1), ago(15), ago(16), ago(17)], goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(broken.streak, 0, "a missed week resets the streak")
    }

    func testCardioCountsTowardTheWeek() {
        // Two lifts this week plus a run; two walks on the same day count once.
        let status = Streak.status(dates: [ago(1), ago(3)], cardioDates: [ago(2), ago(2).addingTimeInterval(-3600)],
                                   goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(status.thisWeek, 3)
        XCTAssertEqual(status.lifts, 2)
        XCTAssertEqual(status.cardio, 1)
        XCTAssertTrue(status.goalReached)
        XCTAssertEqual(WeekText.breakdown(lifts: status.lifts, cardio: status.cardio), "2 lifts + 1 cardio")
        XCTAssertEqual(WeekText.breakdown(lifts: 1, cardio: 0), "1 lift")

        // Cardio keeps an earlier week in the streak.
        let kept = Streak.status(dates: [ago(1), ago(8), ago(9)], cardioDates: [ago(10)], goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(kept.streak, 1)
        let without = Streak.status(dates: [ago(1), ago(8), ago(9)], goal: 3, now: now, calendar: calendar)
        XCTAssertEqual(without.streak, 0)
    }

    func testWeeklySetsPerMuscleGroup() {
        let workouts = [
            workout(1, .chestTriceps, [entry("db_bench", 60, [10, 9, 8]), entry("pushdown", 40, [12, 12])]),
            workout(9, .backBiceps, [entry("db_curl", 30, [10, 10, 10])]),
        ]
        let sets = Stats.weeklySets(workouts, weekOf: now, calendar: calendar)
        XCTAssertEqual(sets[.chest], 3)
        XCTAssertEqual(sets[.triceps], 3.5, "2 pushdown sets plus half of the 3 bench sets")
        XCTAssertEqual(sets[.shoulders], 1.5, "half of the 3 bench sets")
        XCTAssertNil(sets[.biceps], "last week's work is not counted")
    }

    func testMonthlyRecapReadsInPlainLanguage() {
        var first = workout(10, .chestTriceps, [entry("db_bench", 60, [10, 10, 10])])
        first.entries[0].sets[0].isPR = true
        let h = History([first, workout(2, .chestTriceps, [entry("db_bench", 65, [10, 10, 10])])])
        let recap = Recap.make(for: now, history: h, cardioSessions: 2, cardioMiles: 5.5, calendar: calendar)
        XCTAssertEqual(recap.workouts, 2)
        XCTAssertEqual(recap.sets, 6)
        XCTAssertEqual(recap.records, 1)
        XCTAssertEqual(recap.topGroup, .chest)
        XCTAssertEqual(recap.bestGain?.name, "Dumbbell bench press")
        XCTAssertEqual(recap.lines.first, "You lifted 2 times for 6 sets in total.")
        XCTAssertTrue(recap.lines.contains("Cardio: 2 sessions, 5.5 miles."))
        let before = Units.current
        defer { Units.current = before }
        Units.current = .kg
        XCTAssertTrue(recap.lines.contains("Cardio: 2 sessions, 8.9 km."), "Kilograms go with kilometers")
    }
}

final class PlatesTests: XCTestCase {

    func testCommonBarbellWeights() {
        XCTAssertEqual(Plates.text(total: 135), "Each side: 45")
        XCTAssertEqual(Plates.text(total: 160), "Each side: 45 + 10 + 2.5")
        XCTAssertEqual(Plates.text(total: 225), "Each side: 2 × 45")
        XCTAssertEqual(Plates.text(total: 185), "Each side: 45 + 25")
        XCTAssertEqual(Plates.text(total: 45), "Just the bar")
    }

    func testLighterThanTheBarShowsNothing() {
        XCTAssertNil(Plates.text(total: 40))
        XCTAssertNil(Plates.text(total: 0))
    }

    func testWeightThePlatesCannotMakeSaysWhatIsMissing() {
        XCTAssertEqual(Plates.load(total: 137.5), Plates.Load(perSide: [45], leftover: 1.25))
        XCTAssertEqual(Plates.text(total: 137.5), "Each side: 45 + 1.25 more")
    }

    func testPlateLoadedMachineHasNoBar() {
        XCTAssertEqual(Plates.text(total: 180, bar: 0), "Each side: 2 × 45")
        XCTAssertNil(Plates.text(total: 0, bar: 0))
        XCTAssertEqual(Plates.bar(forEquipment: "barbell"), 45)
        XCTAssertEqual(Plates.bar(forEquipment: "legPress"), 0)
        XCTAssertNil(Plates.bar(forEquipment: "dumbbells"))
    }

    func testLoadAlwaysAddsUp() {
        for total in stride(from: 45.0, through: 500, by: 2.5) {
            let load = Plates.load(total: total)!
            XCTAssertEqual(45 + 2 * (load.perSide.reduce(0, +) + load.leftover), total, accuracy: 0.001)
            XCTAssertLessThan(load.leftover, 2.5)
        }
    }

    func testWarmUpsClimbTowardTheWorkingWeight() {
        XCTAssertEqual(WarmUp.sets(target: 135, step: 5, bar: 45),
                       [WarmUpSet(weight: 70, reps: 8), WarmUpSet(weight: 95, reps: 5), WarmUpSet(weight: 115, reps: 3)])
        XCTAssertEqual(WarmUp.sets(target: 225, step: 5, bar: 45).map(\.weight), [115, 160, 190])
    }

    func testWarmUpsNeverReachTheWorkingWeightOrGoBelowTheBar() {
        for target in stride(from: 5.0, through: 400, by: 5) {
            let sets = WarmUp.sets(target: target, step: 5, bar: 45)
            XCTAssertEqual(sets.map(\.weight), sets.map(\.weight).sorted())
            XCTAssertEqual(Set(sets.map(\.weight)).count, sets.count)
            for set in sets {
                XCTAssertLessThan(set.weight, target)
                XCTAssertGreaterThanOrEqual(set.weight, 45)
            }
        }
    }

    func testLightWeightsNeedNoWarmUp() {
        XCTAssertTrue(WarmUp.sets(target: 15, step: 5).isEmpty)
        XCTAssertTrue(WarmUp.sets(target: 55, step: 5, bar: 45).isEmpty)
        XCTAssertTrue(WarmUp.sets(target: 0, step: 5).isEmpty)
    }
}

final class RecordRecountTests: XCTestCase {

    private func input(_ key: String, _ sets: [(Double, Int)]) -> Stats.RecordInput {
        Stats.RecordInput(historyKey: key, sets: sets.map { SetRecord(weight: $0.0, reps: $0.1) })
    }

    func testFirstWorkoutNeverHasRecords() {
        let kinds = Stats.recordKinds([[input("bench", [(100, 8), (105, 8)])]])
        XCTAssertEqual(kinds, [[[nil, nil]]])
    }

    func testLaterWorkoutsAreComparedWithEarlierOnes() {
        let kinds = Stats.recordKinds([
            [input("bench", [(100, 8), (100, 8)])],
            [input("bench", [(105, 8), (105, 8)]), input("curl", [(30, 10)])],
        ])
        XCTAssertEqual(kinds[1][0], [.weight, nil])
        XCTAssertEqual(kinds[1][1], [nil])
    }

    func testLoweringAnOldSetCanCreateALaterRecord() {
        let before = Stats.recordKinds([[input("bench", [(120, 8)])], [input("bench", [(110, 8)])]])
        let after = Stats.recordKinds([[input("bench", [(100, 8)])], [input("bench", [(110, 8)])]])
        XCTAssertEqual(before[1][0], [nil])
        XCTAssertEqual(after[1][0], [.weight])
    }
}

final class TypedWeightTests: XCTestCase {

    func testWholeAndDecimalWeights() {
        XCTAssertEqual(Fmt.parseWeight("225"), 225)
        XCTAssertEqual(Fmt.parseWeight("122.5"), 122.5)
        XCTAssertEqual(Fmt.parseWeight(" 135 "), 135)
    }

    func testCommaDecimalAndUnits() {
        XCTAssertEqual(Fmt.parseWeight("122,5"), 122.5)
        XCTAssertEqual(Fmt.parseWeight("225 lb"), 225)
        XCTAssertEqual(Fmt.parseWeight("45lbs"), 45)
    }

    func testZeroMeansBodyWeight() {
        XCTAssertEqual(Fmt.parseWeight("0"), 0)
    }

    func testRoundsToOneDecimal() {
        XCTAssertEqual(Fmt.parseWeight("47.34"), 47.3)
    }

    func testRejectsNonsense() {
        XCTAssertNil(Fmt.parseWeight(""))
        XCTAssertNil(Fmt.parseWeight("."))
        XCTAssertNil(Fmt.parseWeight("abc"))
        XCTAssertNil(Fmt.parseWeight("-10"))
        XCTAssertNil(Fmt.parseWeight("1.2.3"))
        XCTAssertNil(Fmt.parseWeight("5000"))
    }
}

final class ExportTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func set(_ minutes: Double, _ exercise: String = "Bench press", n: Int = 1, weight: Double = 135, reps: Int = 8,
                     pr: PRKind? = nil) -> ExportSet {
        ExportSet(date: now.addingTimeInterval(minutes * 60), workout: "Chest & triceps", gym: "Home", exercise: exercise,
                  muscle: "Chest", compound: true, equipment: "Barbell", setNumber: n, weight: weight, reps: reps, pr: pr)
    }

    func testHeaderAndOneRowPerSet() {
        let lines = Export.csv([set(0), set(2, n: 2, reps: 7)], timeZone: utc).components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Date,Workout,Gym,Exercise,Muscle,Compound,Equipment,Set,Weight (lb),Reps,Volume (lb),Personal record")
        XCTAssertEqual(lines.count, 4) // header, two sets, final empty line
        XCTAssertTrue(lines[1].hasSuffix(",Chest & triceps,Home,Bench press,Chest,Yes,Barbell,1,135,8,1080,"))
        XCTAssertTrue(lines[2].contains(",2,135,7,945,"))
    }

    func testOldestFirstAndBodyWeight() {
        let csv = Export.csv([set(60, "Dips", weight: 0, reps: 12, pr: .reps), set(0)], timeZone: utc)
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertTrue(lines[1].contains("Bench press"))
        XCTAssertTrue(lines[2].hasSuffix(",Dips,Chest,Yes,Barbell,1,Body weight,12,0,Most reps"))
    }

    func testQuotingAndFormulaSafety() {
        XCTAssertEqual(Export.field("Plain"), "Plain")
        XCTAssertEqual(Export.field("Row, cable"), "\"Row, cable\"")
        XCTAssertEqual(Export.field("6\" grip"), "\"6\"\" grip\"")
        XCTAssertEqual(Export.field("=SUM(A1)"), "'=SUM(A1)")
    }

    func testFileName() {
        XCTAssertTrue(Export.fileName(on: now, timeZone: utc).hasPrefix("Next Up workouts 20"))
        XCTAssertTrue(Export.fileName(on: now, timeZone: utc).hasSuffix(".csv"))
    }
}

final class UnitsTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: Units.key)
        super.tearDown()
    }

    func testPoundsByDefault() {
        XCTAssertEqual(Units.current, .lb)
        XCTAssertEqual(Fmt.lb(135), "135 lb")
        XCTAssertEqual(Units.stepChoices(), [2.5, 5, 10])
    }

    func testKilogramsShowWithoutChangingSavedPounds() {
        Units.current = .kg
        XCTAssertEqual(Fmt.lb(100 * Units.lbPerKg), "100 kg")
        XCTAssertEqual(Fmt.lb(Units.step(2.5)), "1.25 kg")
        XCTAssertEqual(Fmt.weight(135), "61.2")
    }

    func testTypedKilogramsAreSavedAsPounds() {
        Units.current = .kg
        XCTAssertEqual(Fmt.parseWeight("100")!, 100 * Units.lbPerKg, accuracy: 0.0001)
        XCTAssertEqual(Fmt.parseWeight("225 lb"), 225)
        XCTAssertNil(Fmt.parseWeight("1000"))
        Units.current = .lb
        XCTAssertEqual(Fmt.parseWeight("50 kg")!, 50 * Units.lbPerKg, accuracy: 0.0001)
    }

    func testStepsMoveBetweenGrids() {
        XCTAssertEqual(Units.convertStep(5, from: .lb, to: .kg), Units.step(5, in: .kg))
        XCTAssertEqual(Units.convertStep(Units.step(5, in: .kg), from: .kg, to: .lb), 5)
        XCTAssertEqual(Units.convertStep(Units.step(2.5, in: .kg), from: .kg, to: .lb), 2.5)
        // Going back to pounds when only some gyms were switched: the ones already in pounds stay as they are.
        for step in [0, 2.5, 5, 10, 12.5] {
            XCTAssertEqual(Units.convertStrayStep(step, from: .kg, to: .lb), step)
            XCTAssertEqual(Units.convertStrayStep(Units.step(step, in: .kg), from: .kg, to: .lb), step)
            XCTAssertEqual(Units.convertStrayStep(Units.step(step, in: .kg), from: .lb, to: .kg), Units.step(step, in: .kg))
        }
    }

    func testKilogramPlatesOnA20KgBar() {
        Units.current = .kg
        XCTAssertEqual(Plates.text(total: 100 * Units.lbPerKg, bar: Plates.barWeight), "Each side: 25 + 15")
        XCTAssertEqual(Plates.text(total: 20 * Units.lbPerKg, bar: Plates.barWeight), "Just the bar")
        XCTAssertEqual(Plates.text(total: 62.5 * Units.lbPerKg, bar: Plates.barWeight), "Each side: 20 + 1.25")
    }

    func testExportUsesTheChosenUnit() {
        let set = ExportSet(date: Date(timeIntervalSince1970: 0), workout: "W", gym: "G", exercise: "Squat", muscle: "Quads",
                            compound: true, equipment: "Barbell", setNumber: 1, weight: 100 * Units.lbPerKg, reps: 5, pr: nil)
        let csv = Export.csv([set], unit: .kg, timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertTrue(csv.contains("Weight (kg)"))
        XCTAssertTrue(csv.contains(",1,100,5,500,"))
    }
}

final class EffortTests: XCTestCase {
    private func top(_ efforts: [Effort?]) -> Session {
        Session(date: ago(3), sets: efforts.map { SetRecord(weight: 120, reps: 12, effort: $0) })
    }

    func testAFailedSetHoldsTheWeightEvenAtTheTopOfTheRange() {
        let s = suggest([top([nil, nil, .failed])])
        XCTAssertEqual(s.kind, .hold)
        XCTAssertEqual(s.targets.map(\.weight), [120, 120, 120])
        XCTAssertTrue(s.explanation.contains("failed"))
    }

    func testAllEasyJumpsTwoSteps() {
        let s = suggest([top([.easy, .easy, .easy])])
        XCTAssertEqual(s.kind, .increase)
        XCTAssertEqual(s.targets.map(\.weight), [130, 130, 130])
    }

    func testSomeEasyIsStillOneStep() {
        XCTAssertEqual(suggest([top([.easy, nil, .hard])]).targets.map(\.weight), [125, 125, 125])
    }
}

final class ImportTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    func testReadsAStrongExport() throws {
        let csv = """
        Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
        2026-11-20 18:00:00,"Chest, tris",1h 5m,Bench Press (Barbell),1,135,10,0,0,,,
        2026-11-20 18:00:00,"Chest, tris",1h 5m,Bench Press (Barbell),W,45,10,0,0,,,
        2026-11-20 18:00:00,"Chest, tris",1h 5m,Bench Press (Barbell),2,135,8,0,0,,,
        2026-11-20 18:00:00,"Chest, tris",1h 5m,Triceps Pushdown (Cable - Straight Bar),1,50,12,0,0,,,
        2026-11-20 18:00:00,"Chest, tris",1h 5m,Rest Timer,Rest Timer,0,0,0,90,,,
        2026-11-18 07:30:00,Legs,45m,Leg Press,1,200,12,0,0,,,

        """
        let (source, workouts) = try Import.read(csv, unit: .lb, timeZone: utc)
        XCTAssertEqual(source, .strong)
        XCTAssertEqual(workouts.map(\.title), ["Legs", "Chest, tris"])
        let chest = workouts[1]
        XCTAssertEqual(chest.exercises.map(\.name), ["Bench Press (Barbell)", "Triceps Pushdown (Cable - Straight Bar)"])
        XCTAssertEqual(chest.exercises[0].sets, [ImportedSet(weight: 135, reps: 10), ImportedSet(weight: 135, reps: 8)])
        XCTAssertEqual(chest.end.timeIntervalSince(chest.start), 65 * 60)
    }

    func testStrongInKilogramsIsSavedInPounds() throws {
        let csv = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps\n2026-11-20 18:00:00,A,30m,Squat (Barbell),1,100,5\n"
        let (_, workouts) = try Import.read(csv, unit: .kg, timeZone: utc)
        XCTAssertEqual(workouts[0].exercises[0].sets[0].weight, 220.5)
    }

    func testReadsAHevyExportAndSkipsWarmUps() throws {
        let csv = """
        "title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"
        "Pull","20 Nov 2026, 18:00","20 Nov 2026, 19:10","","Lat Pulldown (Cable)","","","0","warmup","20","10","","",""
        "Pull","20 Nov 2026, 18:00","20 Nov 2026, 19:10","","Lat Pulldown (Cable)","","","1","normal","50","10","","",""
        "Pull","20 Nov 2026, 18:00","20 Nov 2026, 19:10","","Plank","","","0","normal","","","","60",""
        """
        let (source, workouts) = try Import.read(csv, unit: .lb, timeZone: utc)
        XCTAssertEqual(source, .hevy)
        XCTAssertEqual(workouts.count, 1)
        XCTAssertEqual(workouts[0].exercises.count, 2)
        XCTAssertEqual(workouts[0].exercises[1].sets, [ImportedSet(weight: 0, reps: 60, timed: true)])
        XCTAssertEqual(workouts[0].exercises[0].sets, [ImportedSet(weight: 110.2, reps: 10)])
        XCTAssertEqual(workouts[0].end.timeIntervalSince(workouts[0].start), 70 * 60)
    }

    func testSemicolonFiles() throws {
        let csv = "Date;Workout Name;Duration;Exercise Name;Set Order;Weight;Reps\n2026-11-20 18:00:00;A;30m;Leg Press;1;100,5;5\n"
        let (_, workouts) = try Import.read(csv, unit: .lb, timeZone: utc)
        XCTAssertEqual(workouts[0].exercises[0].sets[0].weight, 100.5)
    }

    func testOtherFilesAreRefused() {
        XCTAssertThrowsError(try Import.read("Name,Age\nA,3\n", unit: .lb)) { XCTAssertEqual($0 as? Import.Problem, .unknownFormat) }
    }

    func testNamesMatchBuiltInExercises() {
        let expected = [
            "Bench Press (Barbell)": "bb_bench", "Bench Press (Dumbbell)": "db_bench",
            "Incline Bench Press (Dumbbell)": "incline_db_press", "Lat Pulldown (Cable)": "lat_pulldown",
            "Bicep Curl (Dumbbell)": "db_curl", "Hammer Curl (Dumbbell)": "hammer_curl",
            "Seated Row (Cable)": "cable_row", "Triceps Pushdown (Cable - Straight Bar)": "pushdown",
            "Chest Press (Machine)": "machine_chest_press", "Shoulder Press (Dumbbell)": "db_ohp",
            "Lateral Raise (Dumbbell)": "lateral_raise", "Squat (Barbell)": "bb_squat", "Leg Press": "leg_press",
            "Leg Extension (Machine)": "leg_ext", "Romanian Deadlift (Dumbbell)": "db_rdl", "Pull Up": "pullup",
            "Face Pull (Cable)": "face_pull", "Crunch": "crunch",
        ]
        for (name, id) in expected { XCTAssertEqual(Import.match(name), .builtIn(id), name) }
    }

    func testUnknownNamesBecomeYourOwnExercise() {
        XCTAssertEqual(Import.match("Jefferson Squat (Barbell)"), .custom(name: "Barbell jefferson squat", muscle: .quads, equipmentID: "barbell"))
        XCTAssertEqual(Import.match("Hip Thrust (Barbell)"), .builtIn("bb_hip_thrust"))
    }
}

final class LibraryTests: XCTestCase {
    private func first(_ query: String) -> String? { ExerciseSearch.matches(query, in: ExerciseCatalog.all).first?.id }
    private func found(_ query: String) -> [String] { ExerciseSearch.matches(query, in: ExerciseCatalog.all).map(\.id) }

    func testAboutFourHundredExercisesWithUniqueIdsAndNames() {
        let all = ExerciseCatalog.builtIn
        XCTAssertGreaterThan(all.count, 370)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(Set(all.map { $0.name.lowercased() }).count, all.count)
    }

    func testTheEverydaySetComesFirstAndIsUnchanged() {
        // The 71 exercises the app had before the library grew.
        XCTAssertEqual(ExerciseCatalog.builtIn.prefix(ExerciseCatalog.core.count).map(\.id), ExerciseCatalog.core.map(\.id))
        XCTAssertEqual(ExerciseCatalog.core.count, 71)
        XCTAssertTrue(ExerciseCatalog.core.allSatisfy { !ExerciseCatalog.moreIDs.contains($0.id) })
    }

    func testEveryExerciseUsesKnownEquipmentAndASensibleRange() {
        for exercise in ExerciseCatalog.builtIn {
            XCTAssertNotNil(EquipmentCatalog.type(exercise.equipment), exercise.id)
            XCTAssertLessThan(exercise.repLow, exercise.repHigh, exercise.id)
            XCTAssertNotNil(Overlap.movementName(exercise.pattern), exercise.id)
        }
    }

    func testSearchForgivesTyposAndSpacing() {
        XCTAssertTrue(found("dumbell").contains("db_bench"))
        XCTAssertTrue(found("dumbell curl").contains("db_curl"))
        XCTAssertEqual(first("lat pull down"), "lat_pulldown")
        XCTAssertEqual(first("pulldown"), "lat_pulldown")
        XCTAssertTrue(found("tricep pushdwn").contains("pushdown"))
        XCTAssertTrue(found("romainian deadlift").contains("db_rdl"))
        XCTAssertTrue(found("legpress").contains("leg_press"))
    }

    func testSearchUnderstandsShorthand() {
        XCTAssertTrue(found("db press").contains("db_bench"))
        XCTAssertTrue(found("ohp").contains("bb_ohp"))
        XCTAssertTrue(found("rdl").contains("bb_rdl"))
        XCTAssertTrue(found("bb row").contains("bb_row"))
    }

    func testSearchFindsLyingLegCurlByOtherNames() {
        XCTAssertEqual(first("lying leg curl"), "lying_leg_curl")
        XCTAssertEqual(first("laying leg curl"), "lying_leg_curl")
        XCTAssertEqual(first("prone leg curl"), "lying_leg_curl")
        XCTAssertEqual(first("seated leg curl"), "seated_leg_curl")
    }

    func testPlanksAreTimedHoldsAndEasyToFind() {
        XCTAssertEqual(first("plank"), "plank")
        XCTAssertEqual(first("front plank"), "plank")
        XCTAssertEqual(first("forearm plank"), "plank")
        XCTAssertEqual(first("rkc"), "rkc_plank")
        XCTAssertEqual(first("rkc plank"), "rkc_plank")
        XCTAssertTrue(ExerciseCatalog.exercise("plank")!.isTimed)
        XCTAssertTrue(ExerciseCatalog.exercise("rkc_plank")!.isTimed)
        XCTAssertFalse(ExerciseCatalog.exercise("side_plank_dip")!.isTimed)
        XCTAssertEqual(ExerciseCatalog.exercise("rkc_plank")!.muscle.group, .abs)
        XCTAssertEqual(SetCount.amount(weight: 0, count: 45, timed: true), "45 sec")
    }

    func testTimedHoldsGrowFiveSecondsAtATime() {
        let s = Progression.suggest(sessions: [session(3, 0, [30, 30, 30])], range: 30...60, increment: 5,
                                    starterWeight: 0, bodyweight: true, timed: true, now: now)
        XCTAssertEqual(s.targets.map(\.reps), [35, 35, 35])
        XCTAssertTrue(s.explanation.contains("5 seconds"))
    }

    func testSearchByMuscleOrEquipmentAndNothingForNonsense() {
        XCTAssertTrue(found("hamstrings").contains("leg_curl"))
        XCTAssertTrue(found("kettlebell").contains("kb_swing"))
        XCTAssertTrue(found("qqqzzz").isEmpty)
        XCTAssertTrue(found("   ").isEmpty)
    }

    func testTypoDistance() {
        XCTAssertEqual(ExerciseSearch.distance("dumbell", "dumbbell"), 1)
        XCTAssertEqual(ExerciseSearch.distance("cruhc", "crunch"), 2)
        XCTAssertEqual(ExerciseSearch.distance("rwo", "row"), 1)
    }

    func testNewExercisesHaveTipsAndTheEverydayOnesKeepTheirOwn() {
        XCTAssertEqual(FormTips.tips(for: "db_bench").first, "Shoulder blades pinned back and down")
        XCTAssertFalse(FormTips.tips(for: "bb_hip_thrust").isEmpty)
        XCTAssertTrue(FormTips.tips(for: "kb_swing").first?.contains("Hike") ?? false)
    }

    func testSwapsStillPreferTheEverydayExercises() {
        let gym = GymInfo(id: UUID(), name: "G", equipment: [EquipmentInfo(id: UUID(), typeID: "dumbbells", name: "Dumbbells", increment: 5),
                                                              EquipmentInfo(id: UUID(), typeID: "barbell", name: "Barbell", increment: 5)])
        let options = Planner.swapOptions(for: ExerciseCatalog.exercise("db_bench")!, gym: gym, history: History([]))
        XCTAssertEqual(options.first?.exercise.id, "bb_bench")
    }
}

final class RecentlyUsedTests: XCTestCase {
    private let homeID = UUID(), awayID = UUID()

    private func gym(_ id: UUID, _ types: [String]) -> GymInfo {
        GymInfo(id: id, name: "Gym", equipment: types.map { EquipmentInfo(id: UUID(), typeID: $0, name: $0, increment: 5) })
    }

    func testThisGymFirstThenOtherGymsWithLastSet() {
        let history = History([
            workout(1, nil, gym: homeID, [entry("ab_machine", 70, [12]), entry("cable_crunch", 50, [15, 14])]),
            workout(3, nil, gym: awayID, [entry("crunch", 0, [20]), entry("cable_crunch", 40, [15])]),
            workout(5, nil, gym: homeID, [entry("bb_bench", 185, [8])]),
        ])
        let home = gym(homeID, ["abMachine", "cable", "barbell"])
        let recent = Planner.recentlyUsed(history: history, gym: home, group: .abs)
        XCTAssertEqual(recent.map(\.exercise.id), ["ab_machine", "cable_crunch", "crunch"])
        XCTAssertEqual(recent.map(\.atThisGym), [true, true, false])
        XCTAssertEqual(recent[1].lastSet, SetRecord(weight: 50, reps: 15))
        XCTAssertEqual(recent[2].detail, "Last time 20 reps · other gym")
    }

    func testSkipsWhatThisGymCannotDoAndWhatIsExcluded() {
        let history = History([
            workout(1, nil, gym: awayID, [entry("ab_machine", 70, [12]), entry("cable_crunch", 50, [15])]),
        ])
        let noMachine = gym(homeID, ["cable"])
        let recent = Planner.recentlyUsed(history: history, gym: noMachine, group: .abs, excluding: ["cable_crunch"])
        XCTAssertTrue(recent.isEmpty)
    }
}


/// Stacks marked 2.5, 7.5, 12.5 … (5 lb steps that start at 2.5).
final class StackStartTests: XCTestCase {

    func testPlusAndMinusLandOnTheStacksRealWeights() {
        XCTAssertEqual(StackGrid.up(22.5, step: 5, start: 2.5), 27.5)
        XCTAssertEqual(StackGrid.down(22.5, step: 5, start: 2.5), 17.5)
        // A suggestion that was off the stack moves onto it.
        XCTAssertEqual(StackGrid.up(20, step: 5, start: 2.5), 22.5)
        XCTAssertEqual(StackGrid.down(20, step: 5, start: 2.5), 17.5)
        // Never below the top plate, and empty goes straight to it.
        XCTAssertEqual(StackGrid.down(2.5, step: 5, start: 2.5), 2.5)
        XCTAssertEqual(StackGrid.up(0, step: 5, start: 2.5), 2.5)
        // A start of a whole step or more is the same stack.
        XCTAssertEqual(StackGrid.up(22.5, step: 5, start: 7.5), 27.5)
    }

    func testWithoutAStartPlusAndMinusWorkAsBefore() {
        XCTAssertEqual(StackGrid.up(137, step: 5), 142)
        XCTAssertEqual(StackGrid.down(137, step: 5), 132)
        XCTAssertEqual(StackGrid.down(3, step: 5), 0)
        XCTAssertEqual(StackGrid.up(22.5, step: 5, start: 5), 27.5)
    }

    func testStartChoicesFollowTheStep() {
        XCTAssertEqual(StackGrid.startChoices(step: 5, smallest: 2.5), [0, 2.5])
        XCTAssertEqual(StackGrid.startChoices(step: 10, smallest: 2.5), [0, 2.5, 5, 7.5])
        XCTAssertEqual(StackGrid.startChoices(step: 2.5, smallest: 2.5), [0])
        XCTAssertEqual(StackGrid.chosenStart(step: 5, start: 7.5, smallest: 2.5), 2.5)
        XCTAssertEqual(StackGrid.preview(step: 5, start: 2.5, format: { String($0) }), "2.5, 7.5, 12.5 …")
        XCTAssertEqual(StackGrid.preview(step: 5, start: 0, format: { String(Int($0)) }), "5, 10, 15 …")
    }

    func testMovingUpStaysOnTheStack() {
        let up = Progression.suggest(sessions: [session(3, 22.5, [12, 12, 12])], range: 8...12, increment: 5, start: 2.5,
                                     starterWeight: 30, bodyweight: false, now: now)
        XCTAssertEqual(up.kind, .increase)
        XCTAssertEqual(up.targets.map(\.weight), [27.5, 27.5, 27.5])
    }

    func testLayoffAndFirstTimeStayOnTheStack() {
        let layoff = Progression.suggest(sessions: [session(20, 42.5, [10, 10, 10])], range: 8...12, increment: 5, start: 2.5,
                                         starterWeight: 30, bodyweight: false, now: now)
        XCTAssertEqual(layoff.kind, .layoff)
        XCTAssertEqual(layoff.targets[0].weight, 37.5)
        XCTAssertEqual(Progression.reduced(2.5, factor: 0.9, increment: 5, start: 2.5), 2.5)
        let first = Progression.suggest(sessions: [], range: 8...12, increment: 5, start: 2.5,
                                        starterWeight: 30, bodyweight: false, now: now)
        XCTAssertEqual(first.targets[0].weight, 32.5)
    }

    func testWarmUpsUseTheStacksWeights() {
        XCTAssertEqual(WarmUp.sets(target: 52.5, step: 5, start: 2.5).map(\.weight), [27.5, 37.5, 42.5])
    }
}
