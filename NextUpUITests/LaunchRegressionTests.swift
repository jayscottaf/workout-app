import XCTest

final class LaunchRegressionTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testUnavailableAndRestoreKeepMachineHistoryAndSettings() {
        let app = launch()
        addChestPress(in: app)

        app.buttons["machineNotes"].tap()
        let notesField = app.alerts.textFields.firstMatch
        XCTAssertTrue(notesField.waitForExistence(timeout: 5))
        notesField.tap()
        notesField.typeText("Seat 4, handles 2")
        app.alerts.buttons.matching(NSPredicate(format: "label == 'Save'")).firstMatch.tap()
        logChestPress(in: app)
        finishWorkout(in: app)

        app.tabBars.buttons["Gyms"].tap()
        let used = app.buttons["station-chestPress"]
        XCTAssertTrue(used.waitForExistence(timeout: 5), "A machine you used is listed")
        XCTAssertTrue(used.label.contains("Seat 4, handles 2"))
        let edit = app.buttons["editEquipment"]
        for _ in 0..<6 where !edit.isHittable { app.swipeUp() }
        edit.tap()
        let equipment = app.buttons["manageEquipment-chestPress"]
        XCTAssertTrue(equipment.waitForExistence(timeout: 5))
        for _ in 0..<6 where !equipment.isHittable { app.swipeUp() }
        XCTAssertTrue(equipment.label.hasSuffix(", at this gym"), equipment.label)
        equipment.tap()
        XCTAssertTrue(equipment.label.hasSuffix("not at this gym"), equipment.label)
        equipment.tap()
        XCTAssertTrue(equipment.label.hasSuffix(", at this gym"), equipment.label)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Today"].tap()

        addChestPress(in: app)
        XCTAssertTrue(app.buttons["machineNotes"].label.contains("Seat 4, handles 2"))
        XCTAssertTrue(app.buttons["typeWeight"].label.hasPrefix("Weight: 80 "))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last time 80 × 8'")).firstMatch.exists)
    }

    @MainActor
    func testFailedSetSummaryMatchesNextWorkout() {
        checkFailedSet(coach: false)
    }

    @MainActor
    func testCoachMatchesFailedSetAndNextWorkout() {
        checkFailedSet(coach: true)
    }

    @MainActor
    private func checkFailedSet(coach: Bool) {
        let app = launch(coach: coach)
        addChestPress(in: app)
        for _ in 0..<4 { app.buttons["One more rep"].tap() }
        logChestPress(in: app)

        let completed = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Set 1 done: 80 lb for 12 reps'"
        )).firstMatch
        for _ in 0..<5 where !completed.isHittable { app.swipeDown() }
        XCTAssertTrue(completed.isHittable)
        app.buttons["setMenu-1"].tap()
        let failed = app.buttons["Failed a rep"]
        XCTAssertTrue(failed.waitForExistence(timeout: 5))
        failed.tap()
        XCTAssertTrue(completed.label.contains("Failed a rep"))

        showSummary(in: app)
        if coach {
            let tip = app.descendants(matching: .any)["coachTip"]
            XCTAssertTrue(tip.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(tip.label.contains("Start Chest press machine at 80 lb for 12 reps."), tip.label)
        } else {
            let nextTarget = app.staticTexts.matching(NSPredicate(
                format: "label CONTAINS 'Next time, start Chest press machine at 80 lb × 12.'"
            )).firstMatch
            XCTAssertTrue(nextTarget.waitForExistence(timeout: 5), app.debugDescription)
        }
        app.buttons["summaryDone"].tap()

        addChestPress(in: app)
        XCTAssertTrue(app.buttons["typeWeight"].label.hasPrefix("Weight: 80 "))
        XCTAssertTrue(app.buttons["explanation"].label.contains("marked a set as failed"))
    }

    @MainActor
    func testFractionalWeightFitsDuringLoggingAndEditing() {
        let app = launch()
        addChestPress(in: app)
        let weight = app.buttons["typeWeight"]
        for _ in 0..<4 where !weight.isHittable { app.swipeUp() }
        weight.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("127.5")
        app.alerts.buttons.matching(NSPredicate(format: "label == 'Set'")).firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        func checkDigits(_ name: String) {
            XCTAssertTrue(weight.waitForExistence(timeout: 5))
            XCTAssertTrue(weight.label.hasPrefix("Weight: 127.5 "))
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
            // The accessibility label is complete even when the visible number is truncated.
            XCTAssertGreaterThanOrEqual(weight.frame.width, 68, "Allow space for 127.5 between both 44 pt controls")
        }
        checkDigits("127.5 during workout")
        app.buttons["logSet"].tap()
        app.endRest()
        showSummary(in: app)
        let edit = app.buttons["editWorkout"]
        for _ in 0..<5 where !edit.isHittable || edit.frame.maxY > app.buttons["summaryDone"].frame.minY { app.swipeUp() }
        edit.tap()
        let row = app.buttons["editSetRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        checkDigits("127.5 in saved workout")
    }

    @MainActor
    private func launch(coach: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-weightUnit", "lb"]
        if coach { app.launchArguments.append("-coachPreview") }
        app.launch()
        return app
    }

    @MainActor
    private func addChestPress(in app: XCUIApplication) {
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        start.tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        let search = app.textFields["exerciseSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("chest press machine")
        let chestPress = app.buttons["add-machine_chest_press"]
        XCTAssertTrue(chestPress.waitForExistence(timeout: 5))
        chestPress.tap()
        XCTAssertTrue(app.staticTexts["Chest press machine"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func logChestPress(in app: XCUIApplication) {
        let weight = app.buttons["typeWeight"]
        for _ in 0..<5 where !weight.isHittable { app.swipeUp() }
        XCTAssertTrue(weight.isHittable)
        weight.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("80")
        app.alerts.buttons.matching(NSPredicate(format: "label == 'Set'")).firstMatch.tap()
        XCTAssertTrue(weight.label.hasPrefix("Weight: 80 "))
        app.buttons["logSet"].tap()
        app.endRest()
    }

    @MainActor
    private func showSummary(in app: XCUIApplication) {
        app.buttons["finishWorkout"].tap()
        let finish = app.buttons["Finish workout"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func finishWorkout(in app: XCUIApplication) {
        showSummary(in: app)
        app.buttons["summaryDone"].tap()
    }
}
