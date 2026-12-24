import XCTest
@testable import WorkoutCore

final class ContinuityTests: XCTestCase {
    func testBackExtensionSearchAndImportSeparateBenchFromStack() throws {
        let bench = try XCTUnwrap(ExerciseCatalog.exercise("back_ext"))
        let stack = try XCTUnwrap(ExerciseCatalog.exercise("machine_back_ext"))
        XCTAssertTrue(bench.isBodyweight)
        XCTAssertFalse(stack.isBodyweight)
        XCTAssertEqual(bench.equipment, "backExtension")
        XCTAssertEqual(stack.equipmentType.category, .machine)
        XCTAssertEqual(ExerciseCatalog.exercise("back_ext_weighted")?.equipment, bench.equipment)
        XCTAssertEqual(ExerciseSearch.matches("bodyweight back extension", in: ExerciseCatalog.all).first?.id, bench.id)
        for query in ["back extension machine", "lumbar extension", "seated back extension", "back extension stack"] {
            XCTAssertEqual(ExerciseSearch.matches(query, in: ExerciseCatalog.all).first?.id, stack.id, query)
        }
        for title in ["Back Extension (Machine)", "Seated Back Extension", "Back Extension Machine", "Lumbar Extension (Machine)"] {
            XCTAssertEqual(Import.match(title), .builtIn(stack.id), title)
        }
        XCTAssertEqual(Import.match("Back Extension"), .builtIn(bench.id))
        XCTAssertEqual(Import.match("Back Extension (Bodyweight)"), .builtIn(bench.id))
        XCTAssertEqual(Import.match("Weighted Back Extension"), .builtIn("back_ext_weighted"))
    }

    func testBackExtensionSwitchKeepsHistoryPerMachine() throws {
        let bench = try XCTUnwrap(ExerciseCatalog.exercise("back_ext"))
        let stack = try XCTUnwrap(bench.equipmentAlternative)
        XCTAssertEqual(stack.equipmentAlternative?.id, bench.id)
        let pad = EquipmentInfo(id: UUID(), typeID: bench.equipment, name: "Pad", increment: 5)
        let left = EquipmentInfo(id: UUID(), typeID: stack.equipment, name: "Left", increment: 10)
        let right = EquipmentInfo(id: UUID(), typeID: stack.equipment, name: "Right", increment: 10)
        let before = GymInfo(id: UUID(), name: "Iron Works", equipment: [pad])
        let after = GymInfo(id: before.id, name: before.name, equipment: [pad, left, right])
        XCTAssertTrue(Planner.unavailableSwaps(for: bench, gym: before).contains { $0.id == stack.id })
        let record = EntryRecord(exerciseID: bench.id, historyKey: bench.id, sets: [SetRecord(weight: 0, reps: 12)])
        let leftKey = HistoryKey.make(exerciseID: stack.id, equipment: left)
        let stored = EntryRecord(exerciseID: stack.id, historyKey: leftKey, sets: [SetRecord(weight: 60, reps: 10)])
        let history = History([WorkoutRecord(date: Date(), day: nil, gymID: before.id, entries: [record, stored])])
        let match = try XCTUnwrap(Planner.swapOptions(for: bench, gym: after, history: history).first)
        XCTAssertEqual(match.exercise.id, stack.id)
        XCTAssertEqual(match.historyKey, leftKey)
        XCTAssertEqual(HistoryKey.make(exerciseID: bench.id, equipment: pad), bench.id)
        XCTAssertTrue(history.sessions(for: HistoryKey.make(exerciseID: stack.id, equipment: right)).isEmpty)
        let plan = Planner.planExercise(stack, slotID: nil, gym: after, history: history)
        XCTAssertEqual(plan.suggestion.targets.first?.weight, 60)
    }

    func testWatchRetainsSetupAndRejectsRepeat() throws {
        let set = WatchSet(id: UUID(), index: 0, weight: 0, reps: 45, done: false)
        let entry = WatchEntry(id: UUID(), name: "Plank", restSeconds: 60, increment: 5,
                               isBodyweight: true, setup: "Mat by door", timed: true, sets: [set])
        var snapshot = WatchSnapshot(active: WatchWorkout(id: UUID(), title: "Core", startedAt: Date(), entries: [entry]))
        XCTAssertTrue(snapshot.markLogged(setID: set.id, weight: 0, reps: 50))
        XCTAssertFalse(snapshot.markLogged(setID: set.id, weight: 10, reps: 65))
        let decoded = try XCTUnwrap(WatchWire.decode(WatchSnapshot.self, from: WatchWire.encode(snapshot)))
        XCTAssertEqual(decoded.active?.doneSets.count, 1)
        XCTAssertEqual(decoded.active?.doneSets.first?.reps, 50)
        XCTAssertEqual(decoded.active?.entries.first?.setup, entry.setup)
        XCTAssertEqual(decoded.active?.entries.first?.timed, true)
    }

    func testWatchSummaryGivesWayOnlyToAWorkoutUnderWaySinceThatFinish() throws {
        let end = Date(timeIntervalSince1970: 1_000)
        var workout = WatchWorkout(id: UUID(), title: "Back & biceps", startedAt: end.addingTimeInterval(-60), entries: [])
        // An older copy, sent before the phone heard about Finish.
        XCTAssertFalse(workout.isUnderWay(afterFinishing: workout.id, at: end))
        // Carried on earlier, then finished again.
        workout.reopenedAt = end.addingTimeInterval(-10)
        XCTAssertFalse(workout.isUnderWay(afterFinishing: workout.id, at: end))
        // Finished by accident, then Keep going on the phone.
        workout.reopenedAt = end.addingTimeInterval(10)
        let decoded = try XCTUnwrap(WatchWire.decode(WatchWorkout.self, from: WatchWire.encode(workout)))
        XCTAssertTrue(decoded.isUnderWay(afterFinishing: workout.id, at: end))
        // A different workout was started.
        workout.reopenedAt = nil
        XCTAssertTrue(workout.isUnderWay(afterFinishing: UUID(), at: end))
    }

    func testWatchCanReadAnOlderEntryWithoutSetup() throws {
        let legacy = WatchEntry(id: UUID(), name: "Row", restSeconds: 60, increment: 5, isBodyweight: false, sets: [])
        let decoded = try XCTUnwrap(WatchWire.decode(WatchEntry.self, from: WatchWire.encode(legacy)))
        XCTAssertNil(decoded.assisted)
        XCTAssertNil(decoded.setup)
        XCTAssertNil(decoded.timed)
    }

    func testWatchLogSurvivesQueueRoundTrip() {
        let item = WatchLog(workoutID: UUID(), setID: UUID(), weight: 25, reps: 8, at: Date())
        let queue = [item.setID: item]
        XCTAssertEqual(WatchWire.decode([UUID: WatchLog].self, from: WatchWire.encode(queue)), queue)
        let command = WatchCommand.healthFailed(workoutID: item.workoutID)
        XCTAssertEqual(WatchWire.decode(WatchCommand.self, from: WatchWire.encode(command)), command)
    }

    func testCoachCannotChangeOrderOrInventAdvice() {
        let rule = CoachBrief.Brief(verdict: "You beat 2 of 3.", tip: "Stay at 40 lb.")
        for reply in ["You beat 3 of 2.", "Try 2 of 3 next time.", "You beat 2 of 3 and 3 records."] {
            XCTAssertEqual(CoachBrief.checked(reply, rules: rule), rule)
        }
    }

    func testExplicitMachineWinsEvenIfAnotherWasMoreRecent() throws {
        let def = try XCTUnwrap(ExerciseCatalog.exercise("machine_chest_press"))
        var window = EquipmentInfo(id: UUID(), typeID: def.equipment, name: "Window", increment: 2.5)
        window.preferred = true
        let door = EquipmentInfo(id: UUID(), typeID: def.equipment, name: "Door", increment: 10)
        let gym = GymInfo(id: UUID(), name: "North", equipment: [door, window])
        let row = EntryRecord(exerciseID: def.id, historyKey: HistoryKey.make(exerciseID: def.id, equipment: door),
                              sets: [SetRecord(weight: 80, reps: 8)])
        let history = History([WorkoutRecord(date: Date(), day: nil, gymID: gym.id, entries: [row])])
        XCTAssertEqual(Planner.equipment(for: def, gym: gym, history: history)?.id, window.id)
    }

    func testAssistanceExportAndFormulaEscaping() {
        let row = ExportSet(date: Date(), workout: " =workout", gym: "North", exercise: "Pull-up", muscle: "Back",
                            compound: true, equipment: "Tower", setNumber: 1, weight: 40, reps: 9, pr: .assistance,
                            assisted: true)
        let csv = Export.csv([row], unit: .lb)
        XCTAssertTrue(csv.contains("Assistance (lb)"))
        XCTAssertTrue(csv.contains("' =workout"))
        XCTAssertTrue(csv.contains(",,9,,Least assistance,40"))
        XCTAssertFalse(csv.contains("360"))
    }

    func testImplausibleDurationCannotEnterHistory() {
        XCTAssertNil(Import.durationMinutes("inf"))
        XCTAssertNil(Import.durationMinutes("1e19"))
        XCTAssertEqual(Import.durationMinutes("1h 5m"), 65)
    }
}
