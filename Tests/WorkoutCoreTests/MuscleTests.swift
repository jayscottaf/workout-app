import XCTest
@testable import WorkoutCore

/// Muscles worked, muscles missed this week, two exercises doing the same job, and form tips.
final class MuscleTests: XCTestCase {
    private func ex(_ id: String) -> ExerciseDef { ExerciseCatalog.exercise(id)! }

    func testSameMovementIsFlagged() {
        let overlap = Overlap.find(ex("machine_chest_press"), among: [ex("db_bench"), ex("pushdown")])
        XCTAssertEqual(overlap?.other.id, "db_bench")
        XCTAssertEqual(overlap?.kind, .sameMovement)
        XCTAssertEqual(overlap?.message, "Same job as Dumbbell bench press: both flat presses for chest.")
    }

    func testDifferentAngleIsNotFlagged() {
        XCTAssertNil(Overlap.find(ex("incline_db_press"), among: [ex("db_bench")]))
        XCTAssertNil(Overlap.find(ex("db_overhead_ext"), among: [ex("pushdown")]))
        XCTAssertNil(Overlap.find(ex("db_rdl"), among: [ex("leg_curl")]))
        XCTAssertNil(Overlap.find(ex("db_lunge"), among: [ex("leg_ext")]))
        XCTAssertNil(Overlap.find(ex("db_bench"), among: [ex("db_bench")]))
    }

    func testOwnExerciseGetsASofterNote() {
        let own = ExerciseDef(id: "custom-x", name: "Plate press", muscle: .chest, secondary: [], equipment: "dumbbells",
                              pattern: "custom.chest", repLow: 8, repHigh: 12, compound: false, starterWeight: 10)
        let overlap = Overlap.find(own, among: [ex("db_bench")])
        XCTAssertEqual(overlap?.kind, .sameMuscle)
        XCTAssertEqual(overlap?.message, "Also works chest, like Dumbbell bench press.")
    }

    func testWorkCountsMainAndHelperSets() {
        let work = MuscleMap.work([("lat_pulldown", 3), ("cable_row", 3), ("db_curl", 2)])
        XCTAssertEqual(work.first { $0.muscle == .lats }, MuscleWork(muscle: .lats, mainSets: 3, helperSets: 3))
        XCTAssertEqual(work.first { $0.muscle == .upperBack }, MuscleWork(muscle: .upperBack, mainSets: 3, helperSets: 3))
        XCTAssertEqual(work.first { $0.muscle == .biceps }, MuscleWork(muscle: .biceps, mainSets: 2, helperSets: 6))
        XCTAssertNil(work.first { $0.muscle == .chest })
    }

    func testTargetsKeepOrderWithoutRepeats() {
        XCTAssertEqual(MuscleMap.targets(["db_bench", "incline_db_press", "pushdown", "lateral_raise"]), [.chest, .triceps, .delts])
    }

    func testMissedThisWeekSuggestsWhatTheGymHas() {
        let now = Date()
        let bench = EntryRecord(exerciseID: "db_bench", historyKey: "db_bench", slotID: nil,
                                sets: [SetRecord(weight: 30, reps: 10)])
        let history = History([WorkoutRecord(date: now, day: nil, gymID: nil, entries: [bench])])
        let gym = GymInfo(id: UUID(), name: "Gym", equipment: [EquipmentInfo(id: UUID(), typeID: "legCurl", name: "Leg curl", increment: 10)])
        let missed = MuscleMap.missedThisWeek(history: history, gym: gym, now: now)
        XCTAssertFalse(missed.contains { $0.muscle == .chest && $0.part == nil })
        XCTAssertFalse(missed.contains { $0.muscle == .abs })
        XCTAssertEqual(missed.first { $0.muscle == .hamstrings }?.suggestion?.id, "leg_curl")
        // Lats need a pulldown or bar this gym does not have.
        let lats = missed.first { $0.muscle == .lats }
        XCTAssertNotNil(lats)
        XCTAssertNil(lats?.suggestion)
    }

    func testKeptPairIsNotFlagged() {
        let raw = Overlap.keeping("db_row", "bb_row", in: "")
        let kept = Overlap.keptPairs(raw)
        XCTAssertTrue(kept.contains(Overlap.pairKey("bb_row", "db_row")))
        XCTAssertNil(Overlap.find(ex("db_row"), among: [ex("bb_row")], kept: kept))
        XCTAssertNotNil(Overlap.find(ex("db_row"), among: [ex("bb_row")]))
        XCTAssertEqual(Overlap.firstPair([ex("lat_pulldown"), ex("bb_row"), ex("db_row")])?.exercise.id, "db_row")
    }

    func testDifferentPositionOfTheSameMovementIsNotFlagged() {
        let pairs = [("bb_curl", "ez_preacher"), ("bb_curl", "incline_db_curl"), ("cable_row", "bb_row"),
                     ("pushdown", "db_kickback"), ("skullcrusher", "db_overhead_ext"), ("seated_calf", "calf_raise_machine"),
                     ("leg_press", "bb_squat"), ("seated_leg_curl", "lying_leg_curl"), ("face_pull", "reverse_pec_deck"),
                     ("lateral_raise", "cable_lateral"), ("hammer_curl", "reverse_curl"), ("cable_fly_low", "pec_deck")]
        for (a, b) in pairs {
            XCTAssertNil(Overlap.find(ex(a), among: [ex(b)]), "\(a) + \(b)")
            XCTAssertNotNil(ExerciseStyle.difference(ex(a), ex(b)), "\(a) + \(b)")
        }
    }

    func testTrueDuplicatesAreStillFlagged() {
        let pairs = [("bb_curl", "db_curl"), ("ez_preacher", "db_preacher"), ("bb_row", "tbar_row"), ("cable_row", "machine_row"),
                     ("db_bench", "bb_bench"), ("rope_pushdown", "pushdown"), ("leg_press", "narrow_leg_press"), ("bb_squat", "front_squat")]
        for (a, b) in pairs { XCTAssertNotNil(Overlap.find(ex(a), among: [ex(b)]), "\(a) + \(b)") }
        XCTAssertEqual(Overlap.find(ex("db_curl"), among: [ex("bb_curl")])?.message, "Same job as Barbell curl: both standing curls for biceps.")
    }

    func testPairingSaysHowTheyDiffer() {
        let text = ExerciseStyle.pairing(ex("ez_preacher"), among: [ex("bench_dip"), ex("bb_curl")])?.text
        XCTAssertEqual(text, "Pairs well with Barbell curl. This one: arm braced in front, no swinging, hardest near the bottom; "
                       + "more short head and brachialis. Barbell curl: arms at your sides, heaviest weight, hardest mid-range; works both biceps heads evenly.")
        XCTAssertNil(ExerciseStyle.pairing(ex("db_curl"), among: [ex("bb_curl")]))
    }

    func testEveryStyleIsAKnownExerciseWithADescription() {
        for (id, style) in ExerciseStyle.styles {
            guard let exercise = ExerciseCatalog.exercise(id) else { return XCTFail("unknown \(id)") }
            XCTAssertNotNil(ExerciseStyle.infos["\(exercise.pattern)/\(style)"], id)
            XCTAssertNotNil(ExerciseStyle.infos["\(exercise.pattern)/main"], id)
        }
    }

    func testChestDayBreakdown() {
        let ids = DayType.chestTriceps.slots
        let chest = MuscleParts.breakdown(ids, muscle: .chest)
        XCTAssertEqual(chest.map(\.part), ["Upper", "Middle", "Lower"])
        XCTAssertEqual(chest[0].exercises, ["Incline dumbbell press"])
        XCTAssertEqual(chest[1].exercises, ["Dumbbell bench press", "Cable fly"])
        XCTAssertEqual(chest[2].exercises, ["Bench dip"])
        let triceps = MuscleParts.sets([("pushdown", 3), ("db_overhead_ext", 2), ("bench_dip", 3)], muscle: .triceps)
        XCTAssertEqual(triceps.map(\.sets), [2, 6])
        XCTAssertEqual(MuscleParts.label("Long head", of: .triceps), "Triceps long head")
    }

    func testMissedPartWhenMuscleWasTrained() {
        let now = Date()
        let flat = EntryRecord(exerciseID: "db_bench", historyKey: "db_bench", slotID: nil, sets: [SetRecord(weight: 30, reps: 10)])
        let history = History([WorkoutRecord(date: now, day: nil, gymID: nil, entries: [flat])])
        let missed = MuscleMap.missedThisWeek(history: history, gym: nil, now: now)
        let upper = missed.first { $0.muscle == .chest && $0.part == "Upper" }
        XCTAssertEqual(upper?.title, "Upper chest")
        XCTAssertNotNil(upper?.suggestion)
        XCTAssertFalse(missed.contains { $0.muscle == .chest && $0.part == "Lower" })
        XCTAssertFalse(missed.contains { $0.muscle == .chest && $0.part == "Middle" })
    }

    func testHelperSetsCountHalf() {
        let now = Date()
        let deadlift = EntryRecord(exerciseID: "bb_deadlift", historyKey: "bb_deadlift", slotID: nil,
                                   sets: Array(repeating: SetRecord(weight: 135, reps: 5), count: 4))
        let history = History([WorkoutRecord(date: now, day: nil, gymID: nil, entries: [deadlift])])
        let sets = MuscleMap.weeklySets(history.workouts, weekOf: now)
        XCTAssertEqual(sets[.glutes], 4)
        XCTAssertEqual(sets[.lowerBack], 2)
        let missed = MuscleMap.missedThisWeek(history: history, gym: nil, now: now)
        XCTAssertFalse(missed.contains { $0.muscle == .lowerBack }, "4 deadlift sets count as 2 for the lower back")
        XCTAssertTrue(missed.contains { $0.muscle == .chest })
    }

    func testRenamedMuscles() {
        XCTAssertEqual(Muscle.upperBack.title, "Mid back")
        XCTAssertEqual(Muscle.delts.title, "Delts")
        XCTAssertEqual(MuscleParts.parts(of: .biceps), ["Main biceps", "Brachialis"])
    }

    func testEveryExerciseHasFormTips() {
        for exercise in ExerciseCatalog.builtIn {
            XCTAssertFalse(FormTips.tips(for: exercise.id).isEmpty, exercise.id)
        }
    }

    func testExercisesForAMissedPartAreWhatTheGymHasDoneOnesFirst() {
        let brachialis = MusclePart(muscle: .biceps, name: "Brachialis")
        let gym = GymInfo(id: UUID(), name: "Gym", equipment: [EquipmentInfo(id: UUID(), typeID: "cable", name: "Cable", increment: 5)])
        let options = MuscleParts.exercises(for: brachialis, gym: gym, history: History([]))
        XCTAssertFalse(options.isEmpty)
        XCTAssertTrue(options.allSatisfy { MuscleParts.parts(for: $0).contains(brachialis) && Planner.isAvailable($0, gym: gym) })
        XCTAssertTrue(options.contains { $0.id == "rope_hammer" })
        // Already in today's list: left out.
        XCTAssertFalse(MuscleParts.exercises(for: brachialis, gym: gym, history: History([]), excluding: ["rope_hammer"])
            .contains { $0.id == "rope_hammer" })
        // One you have done comes first.
        let done = EntryRecord(exerciseID: "cable_reverse_curl", historyKey: "cable_reverse_curl", slotID: nil,
                               sets: [SetRecord(weight: 25, reps: 12)])
        let history = History([WorkoutRecord(date: Date(), day: nil, gymID: nil, entries: [done])])
        let ranked = MuscleParts.exercises(for: brachialis, gym: nil, history: history)
        XCTAssertEqual(ranked.first?.id, "cable_reverse_curl")
    }
}
