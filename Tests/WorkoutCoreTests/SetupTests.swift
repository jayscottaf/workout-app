import XCTest
@testable import WorkoutCore

/// First launch, settings that follow you to a new iPhone, and "My gym doesn't have this".
final class SetupTests: XCTestCase {
    private func ex(_ id: String) -> ExerciseDef { ExerciseCatalog.exercise(id)! }

    func testSuggestedRoutineFollowsDaysPerWeek() {
        XCTAssertEqual((1...7).map { Presets.suggested(daysPerWeek: $0).id },
                       ["fullBody", "fullBody", "fullBody", "upperLower", "ppl", "ppl", "ppl"])
    }

    func testDistanceFollowsTheWeightUnit() {
        XCTAssertEqual(Units.distance(miles: 5.5, in: .lb), "5.5 miles")
        XCTAssertEqual(Units.distance(miles: 5.5, short: true, in: .lb), "5.5 mi")
        XCTAssertEqual(Units.distance(miles: 5.5, in: .kg), "8.9 km")
        XCTAssertEqual(Units.distance(miles: 5.5, short: true, in: .kg), "8.9 km")
    }

    func testNewPhoneTakesTheSharedSettingsWhole() {
        var shared = TrainingSettings()
        shared.days = Presets.pushPullLegs.days
        shared.weeklyGoal = 5
        shared.unit = .kg
        var local = TrainingSettings()
        local.days = Presets.fullBody.days
        XCTAssertEqual(TrainingSettings.merged(base: nil, local: local, shared: shared), shared)
    }

    func testChangesOnTwoPhonesAreBothKept() {
        let base = TrainingSettings()
        var local = base
        local.restSeconds = 90
        local.weeklyGoal = 4
        var shared = base
        shared.days = Presets.upperLower.days
        shared.weeklyGoal = 5
        let result = TrainingSettings.merged(base: base, local: local, shared: shared)
        XCTAssertEqual(result.restSeconds, 90, "changed only here")
        XCTAssertEqual(result.days, Presets.upperLower.days, "changed only there")
        XCTAssertEqual(result.weeklyGoal, 4, "changed in both: this phone's own change stays")
        XCTAssertEqual(TrainingSettings.merged(base: base, local: base, shared: shared), shared)
    }

    func testSettingsSurviveBeingSaved() throws {
        var settings = TrainingSettings()
        settings.days = Presets.fullBody.days
        settings.keptPairs = "a|b"
        settings.firstWeights = .lighter
        let copy = try JSONDecoder().decode(TrainingSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(copy, settings)
    }

    func testReplacementAvoidsTheMissingMachineAndWhatIsInTheWorkout() {
        let types = ["legPress", "dumbbells", "barbell", "smith"]
        let gym = GymInfo(id: UUID(), name: "Gym", equipment: types.map {
            EquipmentInfo(id: UUID(), typeID: $0, name: $0, increment: 5)
        })
        let first = Planner.replacement(whenMissing: ex("leg_press"), gym: gym, history: History([]), excluding: ["leg_press"])
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first?.equipment, "legPress")
        let second = Planner.replacement(whenMissing: ex("leg_press"), gym: gym, history: History([]),
                                         excluding: ["leg_press", first?.id ?? ""])
        XCTAssertNotEqual(second?.id, first?.id)
        XCTAssertNotEqual(second?.equipment, "legPress")
    }
}
