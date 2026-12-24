import XCTest
@testable import WorkoutCore

/// The end-of-workout coach: verdict, next-time tip (the app's rules pick the weight), the check on the AI's words,
/// the split-balance gap, and the "Send to ChatGPT" text.
final class CoachBriefTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_794_700_000)
    override func setUp() { Units.current = .lb }
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
    private func sets(_ pairs: [(Double, Int)]) -> [SetRecord] { pairs.map { SetRecord(weight: $0.0, reps: $0.1) } }

    private func exercise(_ name: String, today: [(Double, Int)], last: [(Double, Int)]? = nil, range: ClosedRange<Int> = 8...12,
                          increment: Double = 5, start: Double = 0, machine: String = "", settings: String = "",
                          smithBar: Double? = nil, assisted: Bool = false) -> CoachBrief.Exercise {
        let next = Progression.suggest(sessions: [Session(date: now, sets: sets(today))], range: range,
                                       increment: increment, start: start, starterWeight: 0, bodyweight: false, assisted: assisted, now: now)
        return CoachBrief.Exercise(exerciseID: name, name: name, sets: sets(today),
                            earlier: last.map { [Session(date: ago(4), sets: sets($0))] } ?? [],
                            range: range, start: start, assisted: assisted,
                            machine: machine, settings: settings, smithBar: smithBar, next: next)
    }

    // MARK: outcome and tip

    func testOutcomeComparesSetBySet() {
        XCTAssertEqual(CoachBrief.outcome(exercise("A", today: [(50, 10), (50, 9)], last: [(50, 9), (50, 9)])), .better)
        XCTAssertEqual(CoachBrief.outcome(exercise("A", today: [(50, 8)], last: [(50, 9)])), .worse)
        XCTAssertEqual(CoachBrief.outcome(exercise("A", today: [(50, 9)], last: [(50, 9)])), .same)
        XCTAssertEqual(CoachBrief.outcome(exercise("A", today: [(50, 9)])), .first)
        // Assisted: less help is better.
        XCTAssertEqual(CoachBrief.outcome(exercise("A", today: [(40, 8)], last: [(50, 8)], assisted: true)), .better)
    }

    func testTipUsesTheStackAndSeatAtThisGym() {
        // Top of the range on every set on a 2.5, 7.5 … stack: the rules move it up one real step, the tip says where.
        let press = exercise("Chest press", today: [(67.5, 12), (67.5, 12)], last: [(67.5, 11), (67.5, 10)],
                             start: 2.5, machine: "Chest press machine", settings: "Seat 4")
        let tip = CoachBrief.tip([press])
        XCTAssertEqual(tip, "Chest press moves up to 72.5 lb on the stack, seat 4. Aim for 8 or more.")
    }

    func testTipGivesSmithPlatesOnThatGymsBar() {
        let smith = exercise("Smith squat", today: [(130, 12), (130, 12)], range: 8...12, increment: 10, smithBar: 25)
        XCTAssertEqual(CoachBrief.tip([smith]),
                       "Smith squat moves up to 140 lb (each side: 45 + 10 + 2.5 on the 25 lb bar). Aim for 8 or more.")
    }

    func testTipStaysPutInsideTheRange() {
        let curl = exercise("Curl", today: [(25, 10), (25, 9)], last: [(25, 9), (25, 9)], range: 8...12)
        XCTAssertEqual(CoachBrief.tip([curl]),
                       "Stay at 25 lb on Curl and add a rep where you can: 12 on every set earns the next step.")
    }

    func testVerdictCountsWinsAndNamesTheStandout() {
        let input = CoachBrief.Input(title: "Chest & triceps", gymName: "Downtown", date: now, minutes: 52, exercises: [
            exercise("Bench", today: [(60, 10), (60, 10)], last: [(55, 10), (55, 10)]),
            exercise("Pushdown", today: [(40, 12)], last: [(40, 11)]),
            exercise("Fly", today: [(20, 10)], last: [(20, 11)]),
        ])
        let brief = CoachBrief.brief(input)!
        XCTAssertTrue(brief.verdict.hasPrefix("Strong session: you beat last time on 2 of 3 exercises."), brief.verdict)
        XCTAssertTrue(brief.verdict.contains("Bench led the way: 60 × 10, up from 55 × 10."), brief.verdict)
    }

    func testTipUsesTheTopWorkingWeight() {
        // Name both the opening set and the top of the pyramid. 35 and 40 reached 12, so they move up by themselves.
        let press = exercise("Bench", today: [(35, 12), (40, 12), (45, 11)], last: [(35, 12), (40, 11), (45, 10)])
        XCTAssertEqual(CoachBrief.tip([press]), "Start Bench at 40 lb for 8 reps. The heaviest set is 45 lb.")
    }

    func testOneExerciseIsNamed() {
        let input = CoachBrief.Input(title: "Chest", gymName: "", date: now, minutes: 20, exercises: [
            exercise("Bench", today: [(60, 10)], last: [(55, 10)]),
        ])
        XCTAssertTrue(CoachBrief.brief(input)!.verdict.hasPrefix("Strong session: you beat last time on Bench."))
    }

    func testNothingLoggedMeansNoBrief() {
        let input = CoachBrief.Input(title: "Legs", gymName: "", date: now, minutes: 1, exercises: [exercise("Leg press", today: [])])
        XCTAssertNil(CoachBrief.brief(input))
    }

    // MARK: checking the AI's words

    func testNumbersAreFound() {
        XCTAssertEqual(CoachBrief.numbers(in: "Go 72.5 lb, seat 4. Then 3 sets."), ["72.5", "4", "3"])
    }

    func testAIWordsAreKeptOnlyWhenTheNumbersMatch() {
        let rules = CoachBrief.Brief(verdict: "Strong session: you beat last time on 2 of 3 exercises.",
                                     tip: "Chest press moves up to 72.5 lb on the stack, seat 4. Aim for 8 or more.")
        let good = "Nice work: 2 of 3 lifts went up."
        XCTAssertEqual(CoachBrief.checked(good, rules: rules), .init(verdict: good, tip: rules.tip))
        XCTAssertEqual(CoachBrief.checked("Try 80 lb next time.", rules: rules), rules)
        XCTAssertEqual(CoachBrief.checked("72.5 lb today.", rules: rules), rules)
    }

    func testUnmatchedMachineHasNoNextTarget() {
        var press = exercise("Press", today: [(80,12)])
        press.next = nil
        XCTAssertEqual(CoachBrief.tip([press]), "")
    }

    func testCoachRespectsFailedSetAndAssistance() {
        var press = exercise("Press", today: [(80,12)])
        press.sets[0].effort = .failed
        press.next = Progression.suggest(sessions: [Session(date: now, sets: press.sets)], range: press.range,
                                         increment: 10, starterWeight: 0, bodyweight: false, now: now)
        XCTAssertEqual(CoachBrief.tip([press]), "Start Press at 80 lb for 12 reps.")
        let assisted = exercise("Pull-up", today: [(60,12)], increment: 10, assisted: true)
        XCTAssertEqual(CoachBrief.tip([assisted]), "Start Pull-up with 50 lb of assistance for 8 reps.")
    }

    // MARK: balance gap

    private func workout(_ days: Double, _ ids: [String]) -> WorkoutRecord {
        WorkoutRecord(date: ago(days), day: nil, gymID: nil,
                      entries: ids.map { EntryRecord(exerciseID: $0, historyKey: $0, slotID: nil, sets: sets([(30, 10), (30, 10)])) })
    }

    func testGapFindsAMuscleTheSplitMisses() {
        let days = [DayType(id: "a", title: "Chest & triceps", exercises: ["db_bench", "incline_db_press", "pushdown"]),
                    DayType(id: "b", title: "Back & biceps", exercises: ["lat_pulldown", "cable_row", "db_curl"]),
                    DayType(id: "c", title: "Shoulders & legs", exercises: ["db_ohp", "lateral_raise", "leg_press", "leg_curl", "leg_ext"])]
        let history = History((0..<10).map { workout(Double($0) * 3, ["db_bench", "lat_pulldown", "leg_press", "leg_curl", "db_ohp"]) })
        let gap = CoachBrief.gap(history: history, days: days, gym: nil, now: now)
        XCTAssertEqual(gap?.muscle, .rearDelts)
        XCTAssertEqual(gap?.dayTitle, "Shoulders & legs")
        XCTAssertEqual(gap?.exercise.muscle, .rearDelts)
        XCTAssertTrue(gap?.text.hasPrefix("No rear delts work in") ?? false)
        // "Not now" keeps it quiet.
        let next = CoachBrief.gap(history: history, days: days, gym: nil, now: now, dismissed: ["rearDelts"])
        XCTAssertNotEqual(next?.muscle, .rearDelts)
    }

    func testNoGapForNewLifters() {
        let days = [DayType(id: "a", title: "Chest", exercises: ["db_bench"])]
        let history = History([workout(2, ["db_bench"]), workout(0, ["db_bench"])])
        XCTAssertNil(CoachBrief.gap(history: history, days: days, gym: nil, now: now))
    }

    func testNoGapWhenTheRoutineAlreadyTrainsIt() {
        let days = [DayType(id: "a", title: "Back", exercises: ["face_pull"])]
        let history = History((0..<10).map { workout(Double($0) * 3, ["db_bench"]) })
        XCTAssertNotEqual(CoachBrief.gap(history: history, days: days, gym: nil, now: now)?.muscle, .rearDelts)
    }

    // MARK: send to ChatGPT

    func testShareTextIsReadable() {
        let text = WorkoutShareText.make(title: "Back & biceps", date: now, gymName: "Downtown", minutes: 48, exercises: [
            .init(name: "Lat pulldown", sets: [SetRecord(weight: 120, reps: 10, isPR: true), SetRecord(weight: 120, reps: 9)],
                  range: 8...12, lastTime: sets([(115, 10)])),
        ], nextTime: "Next time, stay at 120 lb.")
        XCTAssertTrue(text.contains("Back & biceps"))
        XCTAssertTrue(text.contains("at Downtown, 48 min."))
        XCTAssertTrue(text.contains("• Lat pulldown: 120 × 10 (record), 120 × 9 (aim 8 to 12 reps). Last time: 115 × 10"), text)
        XCTAssertTrue(text.contains("Next Up's plan: Next time, stay at 120 lb."))
        XCTAssertTrue(text.hasSuffix("Keep it short."))
    }
}
