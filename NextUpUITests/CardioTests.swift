import XCTest

final class CardioTests: XCTestCase {
    @MainActor
    func testPhoneOnly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-healthConnected", "NO", "-weightUnit", "lb"]
        app.launch()
        let log = app.buttons["logCardio"]
        XCTAssertTrue(log.waitForExistence(timeout: 30))
        log.tap()
        app.buttons["Completed"].tap()
        app.buttons["saveCardio"].tap()
        XCTAssertTrue(app.alerts["Check cardio"].waitForExistence(timeout: 5))
        app.buttons["OK"].tap()
        for (id, value) in [("cardioMinutes","25"),("cardioDistance","1.5"),("cardioCalories","150")] {
            let field = app.textFields[id]
            field.tap()
            field.typeText(value)
        }
        if app.toolbars.buttons["Done"].exists { app.toolbars.buttons["Done"].tap() }
        app.buttons["saveCardio"].tap()
        // Today keeps one small button; the history lives on Progress.
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["cardioHistory"].exists)
        app.tabBars.buttons["Progress"].tap()
        let history = app.buttons["cardioHistory"]
        for _ in 0..<8 where !(history.exists && history.isHittable) { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        XCTAssertTrue(history.label.contains("25:00") && history.label.contains("150 kcal"), history.label)
        app.tabBars.buttons["Today"].tap()
        log.tap()
        app.buttons["startCardio"].tap()
        app.buttons["Close"].tap()
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        let stop = app.buttons["Stop timer"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        stop.tap()
        app.buttons["saveCardio"].tap()
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        app.tabBars.buttons["Progress"].tap()
        for _ in 0..<8 where !(history.exists && history.isHittable) { app.swipeUp() }
        history.tap()
        XCTAssertTrue(app.navigationBars["Cardio history"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'Next Up'")).count, 2)
    }
}
