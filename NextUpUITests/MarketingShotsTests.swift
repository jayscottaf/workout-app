import XCTest

/// Clean screenshots of the app's main features for the promo video and App Store listing.
/// Never fails on a missing element: it just skips that shot. Names start with "m".
final class MarketingShotsTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMarketingShots() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-weightUnit", "lb"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        sleep(1)
        shot("m01-today")
        app.swipeUp(); sleep(1)
        shot("m02-today-scrolled")
        app.swipeUp(); sleep(1)
        shot("m03-today-scrolled-more")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); sleep(1)

        // Muscle tag opened: parts of the muscle, with "+ Add one" for what's missing.
        if app.buttons["showMuscles"].exists { app.buttons["showMuscles"].tap(); sleep(1) }
        let tags = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tag-'"))
        if tags.count > 0 {
            tags.element(boundBy: min(1, tags.count - 1)).tap(); sleep(1)
            shot("m04-muscle-tag")
            app.swipeUp(); sleep(1)
            shot("m04b-muscle-tag-scrolled")
            app.swipeDown(); app.swipeDown(); sleep(1)
        }

        // Settings: coach nudges and Apple Health.
        let settings = app.buttons["Settings"]
        if settings.waitForExistence(timeout: 3) {
            settings.tap(); sleep(1)
            shot("m05-settings")
            app.swipeUp(); sleep(1)
            shot("m05b-settings-scrolled")
            let done = app.navigationBars.buttons.firstMatch
            if done.exists { done.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(1)
        }

        // Workout: first set pre-filled with last time's numbers.
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        sleep(1)
        shot("m10-logging")
        app.swipeUp(); sleep(1)
        shot("m10b-logging-scrolled")
        app.swipeDown(); app.swipeDown(); sleep(1)

        // Weight steps menu.
        if app.buttons["addMenu"].exists {
            app.openWeightSteps(); sleep(1)
            shot("m11-steps-menu")
            // Close the menu without picking anything.
            // The first tap can close only the steps list and leave the menu it came from open.
            for _ in 0..<3 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
                sleep(1)
                if app.buttons["logSet"].isHittable { break }
            }
        }

        // Log a set: rest timer comes up, then Set rest menu.
        app.buttons["logSet"].tap()
        if app.staticTexts["REST"].waitForExistence(timeout: 5) {
            sleep(2)
            shot("m12-rest")
            let setRest = app.buttons["setRest"]
            if setRest.exists {
                setRest.tap(); sleep(1)
                shot("m13-set-rest-menu")
                // Close the menu, then end the rest.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); sleep(1)
            }
            if app.buttons["endRest"].exists { app.endRest() }
            sleep(1)
        }
        app.buttons["logSet"].tap()
        if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }
        sleep(1)
        shot("m14-after-two-sets")

        // Swap to an equivalent exercise.
        if app.buttons["swapExercise"].exists {
            app.buttons["swapExercise"].tap()
            if app.staticTexts["BEST MATCH"].waitForExistence(timeout: 5) {
                sleep(1)
                shot("m15-swap")
            }
            app.swipeDown(velocity: .fast); sleep(1)
            if app.staticTexts["BEST MATCH"].exists { app.swipeDown(velocity: .fast); sleep(1) }
        }

        XCTAssertTrue(app.staticTexts["BEST MATCH"].waitForNonExistence(timeout: 5))
        addSmithAndCheckPlates(in: app, captureLibrary: true)

        finishAndCaptureSummary(in: app)

        // Today after: streak and what's next.
        if app.buttons["startWorkout"].waitForExistence(timeout: 10) {
            sleep(1)
            shot("m23-today-after")
        }

        // Progress.
        app.tabBars.buttons["Progress"].tap()
        if app.staticTexts["ESTIMATED STRENGTH"].waitForExistence(timeout: 10) {
            sleep(1)
            shot("m30-progress")
            app.swipeUp(); sleep(1)
            shot("m31-progress-more")
            app.swipeUp(); sleep(1)
            shot("m32-progress-more2")
            app.swipeUp(); sleep(1)
            shot("m33-progress-more3")
        }

        // Gyms and a machine's stack numbers.
        app.tabBars.buttons["Gyms"].tap(); sleep(2)
        shot("m40-gyms")
        let firstGym = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fitness' OR label CONTAINS 'Gym'")).firstMatch
        if firstGym.exists {
            firstGym.tap(); sleep(1)
            shot("m41-gym-detail")
            app.swipeUp(); sleep(1)
            shot("m42-gym-detail-more")
        }
    }

    /// Second half: Smith machine plates, summary, progress, gyms. Starts fresh so the first half can't block it.
    @MainActor
    func testMarketingShots2() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-weightUnit", "lb"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        app.buttons["logSet"].tap()
        if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }
        app.buttons["logSet"].tap()
        if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }

        addSmithAndCheckPlates(in: app, captureLibrary: false)

        finishAndCaptureSummary(in: app)
        if app.buttons["startWorkout"].waitForExistence(timeout: 10) {
            sleep(1)
            shot("m23-today-after")
        }

        app.tabBars.buttons["Progress"].tap()
        if app.staticTexts["ESTIMATED STRENGTH"].waitForExistence(timeout: 10) {
            sleep(1)
            shot("m30-progress")
            for i in 1...4 { app.swipeUp(); sleep(1); shot("m3\(i)-progress-more") }
        }

        app.tabBars.buttons["Gyms"].tap(); sleep(2)
        shot("m40-gyms")
        if app.buttons["Iron Works"].exists {
            app.buttons["Iron Works"].tap(); sleep(1)
            shot("m41-gym-detail")
            app.swipeUp(); sleep(1)
            shot("m42-gym-detail-more")
        }
    }

    @MainActor
    private func finishAndCaptureSummary(in app: XCUIApplication) {
        app.buttons["finishWorkout"].tap()
        let confirm = app.buttons["Finish workout"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let done = app.buttons["summaryDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        sleep(1)
        shot("m20-summary")
        app.swipeUp(); sleep(1)
        shot("m21-summary-more")
        app.swipeUp(); sleep(1)
        shot("m22-summary-more2")
        done.tap()
    }

    /// The demo gym can show an installed machine or offer to add it in the library.
    /// Require the actual exercise, plates and bar picker before returning to Finish.
    @MainActor
    private func addSmithAndCheckPlates(in app: XCUIApplication, captureLibrary: Bool) {
        app.buttons["addMenu"].tap()
        let add = app.buttons["Add an exercise"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields["exerciseSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if captureLibrary { shot("m16-library") }
        field.tap()
        field.typeText("smith front squat\n")
        let smith = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier == %@",
            "add-smith_front_squat", "addNew-smith_front_squat"
        )).firstMatch
        XCTAssertTrue(smith.waitForExistence(timeout: 10))
        smith.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Smith machine front squat"].firstMatch.waitForExistence(timeout: 10))
        if !captureLibrary { shot("m17-after-add") }
        let bar = app.buttons["smithBarMenu"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["platesLine"].firstMatch.exists)
        shot("m17-smith")
        bar.tap()
        let choice = app.buttons["25 lb bar"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        shot("m18-smith-bar-menu")
        choice.tap()
        XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["finishWorkout"].isHittable)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
