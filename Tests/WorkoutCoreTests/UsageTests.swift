import XCTest
@testable import WorkoutCore

final class UsageTests: XCTestCase {
    private func signal(_ event: UsageEvent) -> UsageSignal {
        UsageSignal(event, appID: "app", user: "random", date: Date(timeIntervalSince1970: 0), app: "1.0 (32)", system: "iOS 26")
    }

    func testRoughRangesHideTheExactNumbers() {
        XCTAssertEqual(UsageEvent.range(0, [5, 10]), "0-4")
        XCTAssertEqual(UsageEvent.range(5, [5, 10]), "5-9")
        XCTAssertEqual(UsageEvent.range(10, [5, 10]), "10+")
        let sent = signal(.workoutFinished(sets: 17, minutes: 52)).payload
        XCTAssertEqual(sent["Workout.sets"], "15-19")
        XCTAssertEqual(sent["Workout.minutes"], "45-59")
    }

    /// Settings and the privacy policy promise this list. A new count or detail has to change them too.
    func testOnlyTheListedThingsAreSent() {
        let all: [UsageEvent] = [.opened, .setupFinished(routine: "classic", daysPerWeek: 3), .workoutStarted(quick: true),
                                 .workoutFinished(sets: 1, minutes: 1), .workoutDiscarded, .exerciseSwapped, .machineMissing, .cardioLogged]
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertEqual(Set(all.flatMap { signal($0).payload.keys }),
                       ["App.version", "App.system", "Setup.routine", "Setup.daysPerWeek", "Workout.length", "Workout.sets", "Workout.minutes"])
    }

    func testARoutineNameYouMadeUpIsNotSent() {
        XCTAssertEqual(signal(.setupFinished(routine: "My secret plan", daysPerWeek: 4)).payload["Setup.routine"], "other")
    }

    func testTheShapeTelemetryDeckReads() throws {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode([signal(.opened)])) as? [[String: Any]]
        let event = try XCTUnwrap(object?.first)
        XCTAssertEqual(Set(event.keys), ["appID", "clientUser", "type", "receivedAt", "payload"])
        XCTAssertEqual(event["type"] as? String, "App.opened")
        XCTAssertEqual(event["receivedAt"] as? String, "1970-01-01T00:00:00Z")
    }
}
