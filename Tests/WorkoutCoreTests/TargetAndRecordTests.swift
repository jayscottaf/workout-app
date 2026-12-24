import XCTest
@testable import WorkoutCore

/// Sets of different weights, coming back from a break, and what counts as a record.
final class TargetAndRecordTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_794_700_000)

    private func session(_ days: Double, _ sets: [(Double, Int)]) -> Session {
        Session(date: now.addingTimeInterval(-days * 86_400), sets: records(sets))
    }

    private func records(_ sets: [(Double, Int)]) -> [SetRecord] { sets.map { SetRecord(weight: $0.0, reps: $0.1) } }

    /// Hammer curl: 10 to 12 reps, 5 lb steps.
    private func curl(_ sessions: [Session]) -> Suggestion {
        Progression.suggest(sessions: sessions, range: 10...12, increment: 5, starterWeight: 20, bodyweight: false, now: now)
    }

    private let ladder: [(Double, Int)] = [(20, 15), (25, 11), (30, 10)]

    // MARK: sets still to come

    func testSetsFollowTheLastWeightLogged() {
        // Planned 150 on every set. Set 1 at 120 moves set 3 to 120, then set 2 at 160 moves it to 160.
        XCTAssertEqual(Progression.weightToCarry(logged: 120, planned: 150, previous: nil, next: 150, nextPlanned: 150), 120)
        XCTAssertEqual(Progression.weightToCarry(logged: 160, planned: 150, previous: 120, next: 120, nextPlanned: 150), 160)
        // Back on plan for set 2: set 3 follows too.
        XCTAssertEqual(Progression.weightToCarry(logged: 150, planned: 150, previous: 120, next: 120, nextPlanned: 150), 150)
    }

    func testAWeightYouPickedOrPlannedStays() {
        XCTAssertNil(Progression.weightToCarry(logged: 160, planned: 150, previous: 120, next: 140, nextPlanned: 150))
        XCTAssertNil(Progression.weightToCarry(logged: 25, planned: 25, previous: 20, next: 30, nextPlanned: 30))
        XCTAssertNil(Progression.weightToCarry(logged: 110, planned: 110, previous: 100, next: 100, nextPlanned: 100))
    }

    func testUncheckingASetFallsBackToTheOneBefore() {
        // Planned 35. Set 1 at 95 stays logged after set 2 is un-checked, so set 3 is 95, not 35.
        XCTAssertEqual(Progression.weightFollowing([(95, 35)], planned: 35), 95)
        XCTAssertEqual(Progression.weightFollowing([], planned: 35), 35)
        // A ladder logged as planned keeps its plan.
        XCTAssertEqual(Progression.weightFollowing([(20, 20), (25, 25)], planned: 30), 30)
        XCTAssertEqual(Progression.weightFollowing([(120, 150), (150, 150)], planned: 150), 150)
    }

    // MARK: a different weight on each set

    func testEachSetIsJudgedByItself() {
        let s = curl([session(4, ladder)])
        XCTAssertEqual(s.kind, .increase)
        XCTAssertEqual(s.targets.map(\.weight), [25, 25, 30])
        XCTAssertEqual(s.targets.map(\.reps), [10, 12, 11])
        XCTAssertTrue(s.explanation.contains("The set at 20 lb reached 12 reps"), s.explanation)
    }

    func testAFailedSetDoesNotGoUp() {
        var last = session(4, ladder)
        last.sets[0].effort = .failed
        XCTAssertEqual(curl([last]).targets.map(\.weight), [20, 25, 30])
    }

    func testOnlyTheSetThatKeepsFallingShortBacksOff() {
        let s = curl([session(3, [(20, 12), (50, 8)]), session(6, [(20, 11), (50, 8)])])
        XCTAssertEqual(s.targets.map(\.weight), [25, 45])
    }

    func testOneWeakSetDoesNotCutTheOthers() {
        // No set at the top this time: only the 30s fell short twice.
        let s = curl([session(3, [(25, 11), (25, 10), (30, 8)]), session(6, [(20, 15), (25, 11), (30, 8)])])
        XCTAssertEqual(s.kind, .backOff)
        XCTAssertEqual(s.targets.map(\.weight), [25, 25, 25])
        XCTAssertEqual(s.targets.map(\.reps), [12, 11, 10])
        XCTAssertTrue(s.explanation.contains("The set at 30 lb fell under 10 reps twice"), s.explanation)
        let twice: [(Double, Int)] = [(20, 11), (25, 10), (30, 8)]
        XCTAssertEqual(curl([session(3, twice), session(6, twice)]).targets.map(\.weight), [20, 25, 25])
    }

    func testASetThatWentUpIsProgress() {
        let s = curl([session(3, [(25, 11), (25, 11), (30, 10)]), session(6, ladder), session(9, ladder)])
        XCTAssertEqual(s.kind, .progress)
        XCTAssertEqual(s.targets.map(\.weight), [25, 25, 30])
        // The other two did the same three times running, so they hold. The first aims for one more.
        XCTAssertEqual(s.targets.map(\.reps), [12, 11, 10])
    }

    func testALadderStuckOnEverySetHolds() {
        let same: [(Double, Int)] = [(20, 11), (25, 11), (30, 10)]
        let s = curl([session(3, same), session(6, same), session(9, same)])
        XCTAssertEqual(s.kind, .hold)
        XCTAssertEqual(s.targets.map(\.reps), [11, 11, 10])
    }

    func testEvenSetsAfterALadderAreNotAllCut() {
        // 30 dropped to 25, which now falls short for the first time.
        let s = curl([session(3, [(25, 11), (25, 10), (25, 9)]), session(6, [(25, 11), (25, 10), (30, 8)])])
        XCTAssertEqual(s.kind, .progress)
        XCTAssertEqual(s.targets.map(\.weight), [25, 25, 25])
        // Even weights still wait for every set to reach the top.
        let one = curl([session(3, [(25, 12), (25, 10), (25, 10)]), session(6, ladder)])
        XCTAssertEqual(one.targets.map(\.weight), [25, 25, 25])
    }

    func testOnALadderAFailedOrEasySetOnlyChangesItself() {
        var last = session(4, [(20, 12), (25, 12), (30, 12)])
        last.sets[2].effort = .failed
        XCTAssertEqual(curl([last]).targets.map(\.weight), [25, 30, 30])
        last.sets[2].effort = nil
        last.sets[0].effort = .easy
        let s = curl([last])
        XCTAssertEqual(s.targets.map(\.weight), [30, 30, 35])
        XCTAssertFalse(s.explanation.contains("The rest wait"), s.explanation)
    }

    func testTheTextOnlyMentionsSetsInTodaysWorkout() {
        let s = Progression.suggest(sessions: [session(4, [(20, 11), (25, 11), (30, 12)])], range: 10...12, increment: 5,
                                    starterWeight: 20, bodyweight: false, setCount: 2, now: now)
        XCTAssertEqual(s.targets.map(\.weight), [20, 25])
        XCTAssertFalse(s.explanation.contains("30 lb"), s.explanation)
    }

    func testAQuickDayNamesItsOwnHeaviestSet() {
        func quick(_ days: Double, _ sets: [(Double, Int)]) -> Suggestion {
            Progression.suggest(sessions: [session(days, sets)], range: 10...12, increment: 5,
                                starterWeight: 20, bodyweight: false, setCount: 2, now: now)
        }
        XCTAssertTrue(quick(4, [(20, 12), (25, 12), (30, 12)]).explanation.contains("up to 30 lb"))
        XCTAssertTrue(quick(30, [(20, 12), (25, 12), (30, 12)]).explanation.contains("lighter at 20 lb"))
    }

    func testTheLightestWeightIsNotCalledLighter() {
        let even = curl([session(3, [(5, 8), (5, 8)]), session(6, [(5, 8), (5, 8)])])
        XCTAssertEqual(even.targets.map(\.weight), [5, 5])
        XCTAssertTrue(even.explanation.contains("already the lightest"), even.explanation)
        let s = curl([session(3, [(5, 8), (10, 11)]), session(6, [(5, 8), (10, 10)])])
        XCTAssertEqual(s.targets.map(\.weight), [5, 10])
        XCTAssertFalse(s.explanation.contains("lighter"), s.explanation)
    }

    func testGoingUpToEvenWeightsIsNotAStall() {
        let even: [(Double, Int)] = [(25, 11), (25, 11), (25, 11)]
        let s = curl([session(3, even), session(6, even), session(9, [(20, 12), (25, 11), (25, 11)])])
        XCTAssertEqual(s.kind, .progress)
    }

    // MARK: after a break

    func testShortBreakKeepsStrongSetsAndSmallDumbbells() {
        let s = curl([session(16, ladder)])
        XCTAssertEqual(s.kind, .layoff)
        XCTAssertEqual(s.targets.map(\.weight), [20, 25, 30])
        XCTAssertEqual(s.targets.map(\.reps), [12, 10, 10])
        XCTAssertEqual(s.targets[1].beatText, "Last time 25 × 11 · aim for 10")
        XCTAssertTrue(s.explanation.contains("16 days"))
    }

    func testShortBreakStillEasesHeavierWeights() {
        let s = curl([session(28, [(165, 12), (165, 11)])])
        XCTAssertEqual(s.targets.map(\.weight), [165, 150])
        XCTAssertTrue(s.explanation.contains("some sets"), s.explanation)
    }

    func testASetUnderTheRangeIsEasedAfterABreak() {
        XCTAssertEqual(curl([session(16, [(25, 7)])]).targets[0].weight, 20)
    }

    func testLongBreakStartsLighter() {
        XCTAssertEqual(curl([session(29, ladder)]).targets.map(\.weight), [15, 20, 25])
    }

    // MARK: records

    private let best = [SetRecord(weight: 165, reps: 12)]

    func testLightSetsWithManyRepsAreNotRecords() {
        XCTAssertNil(Stats.detectPR(weight: 120, reps: 17, prior: best))
        XCTAssertNil(Stats.detectPR(weight: 160, reps: 13, prior: best))
        XCTAssertNil(Stats.detectPR(weight: 120, reps: 40, prior: best))
    }

    func testHeaviestWeightCountsAtAnyReps() {
        XCTAssertEqual(Stats.detectPR(weight: 170, reps: 15, prior: best), .weight)
        XCTAssertEqual(Stats.detectPR(weight: 165, reps: 13, prior: best), .reps)
    }

    func testAnEarlierLongSetStillHasToBeBeaten() {
        let long = [SetRecord(weight: 100, reps: 15)]
        XCTAssertNil(Stats.detectPR(weight: 95, reps: 12, prior: long))
    }

    func testBodyweightKeepsItsOwnRule() {
        let prior = [SetRecord(weight: 25, reps: 8), SetRecord(weight: 0, reps: 12)]
        XCTAssertEqual(Stats.detectPR(weight: 0, reps: 13, prior: prior, bodyweight: true), .reps)
    }

    func testOneBadgePerExercise() {
        // Each set beats the one before: only the best keeps the badge.
        XCTAssertEqual(Stats.entryKinds(records([(170, 8), (175, 8), (175, 9)]), past: best), [nil, nil, .reps])
        // A lighter set later does not take it from the heaviest weight.
        XCTAssertEqual(Stats.entryKinds(records([(170, 1), (168, 12)]), past: best), [.weight, nil])
        // A heavier one does take it from an estimate.
        XCTAssertEqual(Stats.entryKinds(records([(160, 12), (170, 8)]), past: records([(165, 8)])), [nil, .weight])
        XCTAssertEqual(Stats.entryKinds(records([(200, 5)]), past: []), [nil])
        XCTAssertEqual(Stats.entryKinds(records([(0, 50), (0, 55)]), past: records([(0, 45)]), timed: true), [nil, .hold])
        XCTAssertEqual(Stats.entryKinds(records([(50, 8), (40, 8)]), past: records([(60, 8)]), assisted: true), [nil, .assistance])
    }
}
