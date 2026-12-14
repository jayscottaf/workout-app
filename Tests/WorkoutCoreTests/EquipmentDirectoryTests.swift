import XCTest
@testable import WorkoutCore

final class EquipmentDirectoryTests: XCTestCase {
    func testRecentsUseTheMuscleActuallyTrained() {
        let last: [EquipmentDirectory.Usage: Date] = [
            .init(typeID: "calfRaise", group: .legs): Date(timeIntervalSince1970: 20),
            .init(typeID: "cable", group: .back): Date(timeIntervalSince1970: 10)
        ]
        XCTAssertEqual(EquipmentDirectory.recentTypes(last, group: nil), ["calfRaise", "cable"])
        XCTAssertEqual(EquipmentDirectory.recentTypes(last, group: .back), ["cable"])
        XCTAssertTrue(EquipmentDirectory.recentTypes(last, group: .chest).isEmpty)
    }

    func testRecentEquipmentIsDistinctAndKeepsAllMatches() {
        let matches = EquipmentDirectory.matching(group: .back)
        let ids = ["legPress", "backExtensionMachine", "backExtensionMachine", "backExtension", "cable", "seatedRow"]
        let result = EquipmentDirectory.sections(matches, recentIDs: ids, query: "")
        XCTAssertEqual(result.recent.map(\.id), ["backExtensionMachine", "backExtension", "cable"])
        XCTAssertEqual(result.other, matches.filter { !result.recent.contains($0) })
        XCTAssertEqual(result.recent.count + result.other.count, matches.count)
    }

    func testSearchPreservesRankingEvenWithRecentEquipment() {
        let matches = EquipmentDirectory.matching("back extension")
        let result = EquipmentDirectory.sections(matches, recentIDs: ["backExtensionMachine", "cable"], query: "back extension")
        XCTAssertEqual(result.other, matches)
        XCTAssertTrue(result.recent.isEmpty)
    }

    func testEveryStationHasASupportedExerciseAndMuscleFilter() {
        let all = EquipmentDirectory.matching()
        XCTAssertEqual(Set(all.map(\.id)), Set(EquipmentCatalog.builtIn.map(\.id)))
        XCTAssertEqual(all.map(\.name), all.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        let groups = Dictionary(uniqueKeysWithValues: MuscleGroup.allCases.map { ($0, EquipmentDirectory.matching(group: $0)) })
        for type in all {
            let exercises = EquipmentDirectory.exercises(on: type, gym: nil)
            XCTAssertFalse(exercises.isEmpty, type.name)
            for exercise in exercises {
                XCTAssertTrue(groups[exercise.muscle.group]?.contains(type) == true, exercise.name)
            }
        }
    }

    func testBackFilterSeparatesBenchAndStackAndKeepsCableInEachGroup() {
        let back = EquipmentDirectory.matching(group: .back).map(\.id)
        XCTAssertTrue(back.contains("backExtension"))
        XCTAssertTrue(back.contains("backExtensionMachine"))
        XCTAssertTrue(back.contains("cable"))
        XCTAssertEqual(back.filter { $0 == "cable" }.count, 1)
        XCTAssertFalse(back.contains("legPress"))
        let chest = EquipmentDirectory.matching(group: .chest).map(\.id)
        XCTAssertTrue(chest.contains("cable"))
        XCTAssertFalse(chest.contains("backExtensionMachine"))
        XCTAssertEqual(EquipmentDirectory.matching("lumbar", group: .back).first?.id, "backExtensionMachine")
        XCTAssertTrue(EquipmentDirectory.matching("lumbar", group: .chest).isEmpty)
        XCTAssertEqual(EquipmentDirectory.matching("roman chair").first?.id, "backExtension")
    }

    func testSearchByStationNameAndExercise() {
        let saved = EquipmentInfo(id: UUID(), typeID: "backExtensionMachine", name: "Window stack", increment: 2.5)
        let gym = GymInfo(id: UUID(), name: "West", equipment: [saved])
        for query in ["window", "lumbar", "seated back", "back extensions"] {
            XCTAssertEqual(EquipmentDirectory.matching(query, gym: gym, onlyHere: true).map(\.id), [saved.typeID], query)
        }
        XCTAssertTrue(EquipmentDirectory.matching("roman chair", gym: gym, onlyHere: true).isEmpty)
        XCTAssertTrue(EquipmentDirectory.matching("rope pushdown").contains { $0.id == "cable" })
        XCTAssertEqual(EquipmentDirectory.matching("torso rotation").first?.id, "torsoRotation")
        XCTAssertEqual(EquipmentDirectory.matching("prone hamstring").first?.id, "lyingLegCurl")
    }

    func testOnlyExactStackMatchesTheBuiltInMachine() {
        var type = EquipmentType(id: "custom-a", name: "Back Extension Machine", category: .machine,
                                 defaultIncrement: 2.5, loading: "Weight stack")
        XCTAssertEqual(type.catalogID, "backExtensionMachine")
        type = EquipmentType(id: "custom-b", name: "Back Extension Machine", category: .machine,
                             defaultIncrement: 10, loading: "Plate-loaded")
        XCTAssertEqual(type.catalogID, type.id)
        let distinct = EquipmentType(id: "custom-c", name: "North Back Extension Machine", category: .machine,
                                     defaultIncrement: 5, loading: "Weight stack")
        XCTAssertEqual(distinct.catalogID, distinct.id)
    }

    func testExistingRotaryTorsoHistorySurvivesMoreSpecificEquipment() throws {
        let exercise = try XCTUnwrap(ExerciseCatalog.exercise("ab_machine_twist"))
        let general = EquipmentInfo(id: UUID(), typeID: "abMachine", name: "Original", increment: 5)
        let new = EquipmentInfo(id: UUID(), typeID: "torsoRotation", name: "Rotary", increment: 10)
        let gym = GymInfo(id: UUID(), name: "West", equipment: [general])
        let key = HistoryKey.make(exerciseID: exercise.id, equipment: general)
        let prior = EntryRecord(exerciseID: exercise.id, historyKey: key, sets: [SetRecord(weight: 35, reps: 12)])
        let history = History([WorkoutRecord(date: Date(), day: nil, gymID: gym.id, entries: [prior])])
        XCTAssertFalse(Planner.isAvailable(exercise, gym: gym, history: History([])))
        XCTAssertTrue(Planner.isAvailable(exercise, gym: gym, history: history))
        XCTAssertEqual(Planner.planExercise(exercise, slotID: nil, gym: gym, history: history).historyKey, key)
        let expanded = GymInfo(id: gym.id, name: gym.name, equipment: [general, new])
        let plan = Planner.planExercise(exercise, slotID: nil, gym: expanded, history: history)
        XCTAssertEqual(plan.equipment?.id, new.id)
        XCTAssertNotEqual(plan.historyKey, key)
    }
}
