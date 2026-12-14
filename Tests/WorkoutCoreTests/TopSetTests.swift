import XCTest
@testable import WorkoutCore

/// Progression checks across the whole catalog: reaching the top of the range always moves forward,
/// in the workout (next set) and next time, and assisted machines move forward by taking help away.
final class TopSetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_794_700_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    // MARK: next set, in the workout

    func testReachingTopOfRangeStepsUp() {
        // Reverse pec deck, 12 to 15, 5 lb steps: 85 x 15 -> next set 90.
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 85, reps: 15, repHigh: 15, increment: 5), 90)
    }

    func testGoingPastTopStepsUp() {
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 85, reps: 17, repHigh: 15, increment: 5), 90)
    }

    func testInsideRangeLeavesWeightAlone() {
        XCTAssertNil(Progression.weightAfterTopSet(weight: 85, reps: 14, repHigh: 15, increment: 5))
    }

    func testOffsetStackSnapsToItsNumbers() {
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 42.5, reps: 12, repHigh: 12, increment: 5, start: 2.5), 47.5)
    }

    func testSmithAndBarbellUseTheirStep() {
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 80, reps: 10, repHigh: 10, increment: 10), 90)
    }

    func testBodyweightAndNoWeightStayPut() {
        XCTAssertNil(Progression.weightAfterTopSet(weight: 0, reps: 20, repHigh: 15, increment: 5))
        XCTAssertNil(Progression.weightAfterTopSet(weight: 25, reps: 20, repHigh: 15, increment: 5, isBodyweight: true))
    }

    func testAssistedTakesHelpAway() {
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 60, reps: 10, repHigh: 10, increment: 10, assisted: true), 50)
        XCTAssertEqual(Progression.weightAfterTopSet(weight: 5, reps: 10, repHigh: 10, increment: 10, assisted: true), 0)
    }

    func testEveryWeightedExerciseStepsForwardAtTop() {
        for exercise in ExerciseCatalog.all where !exercise.isBodyweight && !exercise.isTimed {
            let step = exercise.equipmentType.step
            guard step > 0 else { continue }
            let weight = Progression.roundTo(max(exercise.starterWeight, step * 4), step)
            let next = Progression.weightAfterTopSet(weight: weight, reps: exercise.repHigh, repHigh: exercise.repHigh,
                                                     increment: step, assisted: exercise.isAssisted)
            XCTAssertNotNil(next, exercise.id)
            if exercise.isAssisted {
                XCTAssertLessThan(next ?? weight, weight, exercise.id)
            } else {
                XCTAssertGreaterThan(next ?? weight, weight, exercise.id)
            }
        }
    }

    // MARK: next time

    private func topSession(_ weight: Double, _ reps: Int) -> [Session] {
        [Session(date: ago(3), sets: Array(repeating: SetRecord(weight: weight, reps: reps), count: 3))]
    }

    func testEveryExerciseMovesForwardNextTimeAfterTopOnEverySet() {
        for exercise in ExerciseCatalog.all {
            let step = exercise.equipmentType.step
            let weight = exercise.isBodyweight ? 0 : Progression.roundTo(max(exercise.starterWeight, step * 4), step)
            let s = Progression.suggest(sessions: topSession(weight, exercise.repHigh), range: exercise.range, increment: step,
                                        starterWeight: exercise.starterWeight, bodyweight: exercise.isBodyweight,
                                        timed: exercise.isTimed, assisted: exercise.isAssisted, now: now)
            let target = s.targets[0]
            if weight == 0 {
                XCTAssertGreaterThan(target.reps, exercise.repHigh, exercise.id)   // reps (or seconds) only
            } else if exercise.isAssisted {
                XCTAssertLessThan(target.weight, weight, exercise.id)
            } else {
                XCTAssertGreaterThan(target.weight, weight, exercise.id)
            }
        }
    }

    func testAssistedLayoffAndBackOffAddHelp() {
        let layoff = Progression.suggest(sessions: [Session(date: ago(20), sets: [SetRecord(weight: 60, reps: 8)])],
                                         range: 6...10, increment: 10, starterWeight: 60, bodyweight: false,
                                         assisted: true, now: now)
        XCTAssertEqual(layoff.kind, .layoff)
        XCTAssertGreaterThan(layoff.targets[0].weight, 60)

        let tough = [Session(date: ago(2), sets: [SetRecord(weight: 60, reps: 4)]),
                     Session(date: ago(5), sets: [SetRecord(weight: 60, reps: 5)])]
        let backOff = Progression.suggest(sessions: tough, range: 6...10, increment: 10, starterWeight: 60, bodyweight: false,
                                          assisted: true, now: now)
        XCTAssertEqual(backOff.kind, .backOff)
        XCTAssertGreaterThan(backOff.targets[0].weight, 60)
    }

    func testAssistedHintSaysLessHelp() {
        let target = SetTarget(weight: 50, reps: 6, lastWeight: 60, lastReps: 10, assisted: true)
        XCTAssertTrue(target.beatText.hasPrefix("Less help than"), target.beatText)
    }
}
