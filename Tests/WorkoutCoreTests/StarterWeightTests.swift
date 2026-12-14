import XCTest
@testable import WorkoutCore

/// The optional sex answer only changes the first-time guess, and only ever makes it lighter.
final class StarterWeightTests: XCTestCase {
    private func def(_ id: String) -> ExerciseDef { ExerciseCatalog.exercise(id)! }

    func testSkippingOrMaleKeepsTheCatalogWeights() {
        for id in ["bb_bench", "db_curl", "leg_press", "assisted_pullup"] {
            XCTAssertEqual(StarterWeights.weight(for: def(id), load: StartingLoad.resolve(saved: nil, legacy: nil)), def(id).starterWeight)
            XCTAssertEqual(StarterWeights.weight(for: def(id), load: StartingLoad.resolve(saved: nil, legacy: "male")), def(id).starterWeight)
        }
    }

    func testLighterStartsLighterUpperBodyMoreThanLegs() {
        XCTAssertEqual(StarterWeights.weight(for: def("db_bench"), load: .lighter), 15)   // 30 → 15 per dumbbell
        XCTAssertEqual(StarterWeights.weight(for: def("db_curl"), load: .lighter), 10)    // 20 → 10
        XCTAssertEqual(StarterWeights.weight(for: def("leg_press"), load: .lighter), 108, accuracy: 0.01) // 180 × 0.6, rounded later
        XCTAssertEqual(StarterWeights.weight(for: def("lat_pulldown"), load: .lighter), 40)
    }

    func testLighterNeverBelowTheEmptyBar() {
        XCTAssertEqual(StarterWeights.weight(for: def("bb_curl"), load: .lighter), Plates.barWeight)
        XCTAssertEqual(StarterWeights.weight(for: def("bb_bench"), load: .lighter), 47.5) // 95 × 0.5, above the 45 lb bar
    }

    func testAssistedMachinesGiveMoreHelp() {
        XCTAssertEqual(StarterWeights.weight(for: def("assisted_pullup"), load: .lighter), 90)
    }

    func testBodyWeightStaysBodyWeight() {
        XCTAssertEqual(StarterWeights.weight(for: def("pushup"), load: .lighter), 0)
    }

    func testTinyGuessStartsOnTheLightestRealWeight() {
        // A 2 lb guess rounds to 0 on 5 lb steps; the first suggestion should be 5, not 0.
        let s = Progression.suggest(sessions: [], range: 10...15, increment: 5, starterWeight: 2, bodyweight: false)
        XCTAssertEqual(s.kind, .firstTime)
        XCTAssertEqual(s.targets.first?.weight, 5)
    }

    func testUpgradeKeepsFirstSessionLoadAndRespectsExplicitChoice() {
        XCTAssertEqual(StartingLoad.resolve(saved: nil, legacy: "female"), .lighter)
        XCTAssertEqual(StartingLoad.resolve(saved: "Standard", legacy: "female"), .standard)
    }
}
