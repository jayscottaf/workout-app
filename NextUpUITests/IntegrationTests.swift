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
        share.tap()
        XCTAssertTrue(app.navigationBars["Preview summary"].waitForExistence(timeout: 5))
        let include = app.switches["Include previous sets and next plan"]
        XCTAssertEqual(include.value as? String, "0")
        app.buttons["Cancel"].tap()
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

    @MainActor
    func testRecoveryAndRestoreInIsolatedStores() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-recoveryTests"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recovery checks passed"].waitForExistence(timeout: 30), app.debugDescription)
    }

    @MainActor
    func testSetupAndSaveRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-setupPreview", "-failFirstLog"]
        app.launch()
        XCTAssertTrue(app.buttons["welcomeDone"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.segmentedControls["welcomeUnit"].exists)
        XCTAssertTrue(app.segmentedControls["startingLoad"].exists)
        app.buttons["welcomeDone"].tap()
        XCTAssertTrue(app.buttons["welcomeDone"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 10))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        app.buttons["logSet"].tap()
        let retry = app.buttons["Retry save"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["logSet"].exists)
    }

    @MainActor
    func testSwapDefaultsToTodayAndAllowsGymChoice() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["swapExercise"].waitForExistence(timeout: 10))
        app.buttons["swapExercise"].tap()
        let control = app.segmentedControls["swapDuration"]
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        XCTAssertTrue(control.buttons["Just today"].isSelected)
        control.buttons["Always here"].tap()
        XCTAssertTrue(control.buttons["Always here"].isSelected)
    }
}
