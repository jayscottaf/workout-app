import XCTest
@testable import WorkoutCore

/// The optional sex answer only changes the first-time guess, and only ever makes it lighter.
final class StarterWeightTests: XCTestCase {
    private func def(_ id: String) -> ExerciseDef { ExerciseCatalog.exercise(id)! }

    func testSkippingOrMaleKeepsTheCatalogWeights() {
        for id in ["bb_bench", "db_curl", "leg_press", "assisted_pullup"] {
            XCTAssertEqual(StarterWeights.weight(for: def(id), sex: .unspecified), def(id).starterWeight)
            XCTAssertEqual(StarterWeights.weight(for: def(id), sex: .male), def(id).starterWeight)
        }
    }

    func testFemaleStartsLighterUpperBodyMoreThanLegs() {
        XCTAssertEqual(StarterWeights.weight(for: def("db_bench"), sex: .female), 15)   // 30 → 15 per dumbbell
        XCTAssertEqual(StarterWeights.weight(for: def("db_curl"), sex: .female), 10)    // 20 → 10
        XCTAssertEqual(StarterWeights.weight(for: def("leg_press"), sex: .female), 108, accuracy: 0.01) // 180 × 0.6, rounded later
        XCTAssertEqual(StarterWeights.weight(for: def("lat_pulldown"), sex: .female), 40)
    }

    func testFemaleNeverBelowTheEmptyBar() {
        XCTAssertEqual(StarterWeights.weight(for: def("bb_curl"), sex: .female), Plates.barWeight)
        XCTAssertEqual(StarterWeights.weight(for: def("bb_bench"), sex: .female), 47.5) // 95 × 0.5, above the 45 lb bar
    }

    func testAssistedMachinesGiveMoreHelp() {
        XCTAssertEqual(StarterWeights.weight(for: def("assisted_pullup"), sex: .female), 90)
    }

    func testBodyWeightStaysBodyWeight() {
        XCTAssertEqual(StarterWeights.weight(for: def("pushup"), sex: .female), 0)
    }

    func testTinyGuessStartsOnTheLightestRealWeight() {
        // A 2 lb guess rounds to 0 on 5 lb steps; the first suggestion should be 5, not 0.
        let s = Progression.suggest(sessions: [], range: 10...15, increment: 5, starterWeight: 2, bodyweight: false)
        XCTAssertEqual(s.kind, .firstTime)
        XCTAssertEqual(s.targets.first?.weight, 5)
    }
}
