import XCTest

final class IntegrationTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testRestOvertimeAndCoachPreview() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-coachPreview", "-restSeconds", "5"]
        app.launch()
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        start.tap()
        let log = app.buttons["logSet"]
        XCTAssertTrue(log.waitForExistence(timeout: 10))
        log.tap()
        XCTAssertTrue(app.staticTexts["REST OVER"].waitForExistence(timeout: 15))
        app.buttons["Add 15 seconds of rest"].tap()
        XCTAssertTrue(app.staticTexts["REST"].waitForExistence(timeout: 5))
        app.endRest()
        app.buttons["finishWorkout"].tap()
        let finish = app.buttons["Finish workout"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        XCTAssertTrue(app.staticTexts["coachVerdict"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["coachTip"].waitForExistence(timeout: 5))
        let share = app.buttons["sendToChatGPT"]
        for _ in 0..<5 where !share.isHittable { app.swipeUp() }
        XCTAssertTrue(share.isHittable)
    }

    @MainActor
    func testHealthAccessHelpWithNoData() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-healthConnected", "YES"]
        app.launch()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let help = app.buttons["openHealth"]
        for _ in 0..<6 {
            if help.exists && help.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(help.isHittable)
        XCTAssertTrue(app.buttons["Check again"].exists)
    }
}
