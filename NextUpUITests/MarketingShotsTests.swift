import XCTest

/// Clean screenshots of the app's main features for the promo video and App Store listing.
/// Never fails on a missing element: it just skips that shot. Names start with "m".
final class MarketingShotsTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func testMarketingShots() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        guard app.buttons["startWorkout"].waitForExistence(timeout: 30) else { return }
        sleep(1)
        shot("m01-today")
        app.swipeUp(); sleep(1)
        shot("m02-today-scrolled")
        app.swipeUp(); sleep(1)
        shot("m03-today-scrolled-more")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); sleep(1)

        // Muscle tag opened: parts of the muscle, with "+ Add one" for what's missing.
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
        guard app.buttons["logSet"].waitForExistence(timeout: 10) else { return }
        sleep(1)
        shot("m10-logging")
        app.swipeUp(); sleep(1)
        shot("m10b-logging-scrolled")
        app.swipeDown(); app.swipeDown(); sleep(1)

        // Weight steps menu.
        if app.buttons["stepMenu"].exists {
            app.buttons["stepMenu"].tap(); sleep(1)
            shot("m11-steps-menu")
            // Close the menu without picking anything.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            sleep(1)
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
                if app.buttons["End rest now"].exists { app.buttons["End rest now"].tap() }
            }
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

        // Add a Smith machine exercise: plates per side and the bar weight.
        if app.buttons["addMenu"].exists {
            app.buttons["addMenu"].tap()
            if app.buttons["Add an exercise"].waitForExistence(timeout: 3) {
                app.buttons["Add an exercise"].tap()
                if app.textFields["exerciseSearch"].waitForExistence(timeout: 5) {
                    sleep(1)
                    shot("m16-library")
                    let field = app.textFields["exerciseSearch"]
                    field.tap(); field.typeText("smith front squat")
                    let smith = app.buttons["add-smith_front_squat"]
                    if smith.waitForExistence(timeout: 5) {
                        smith.tap(); sleep(2)
                        // The added exercise may need opening from the list.
                        let platesLine = app.otherElements["platesLine"]
                        if !platesLine.exists, app.staticTexts["Smith machine front squat"].exists {
                            app.staticTexts["Smith machine front squat"].firstMatch.tap(); sleep(1)
                        }
                        shot("m17-smith")
                        if app.buttons["smithBarMenu"].exists {
                            app.buttons["smithBarMenu"].tap(); sleep(1)
                            shot("m18-smith-bar-menu")
                            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); sleep(1)
                        }
                    }
                }
            }
        }

        // Finish: summary with muscles worked.
        if app.buttons["finishWorkout"].exists {
            app.buttons["finishWorkout"].tap()
            let confirm = app.buttons["Finish workout"]
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            if app.buttons["summaryDone"].waitForExistence(timeout: 10) {
                sleep(1)
                shot("m20-summary")
                app.swipeUp(); sleep(1)
                shot("m21-summary-more")
                app.swipeUp(); sleep(1)
                shot("m22-summary-more2")
                app.buttons["summaryDone"].tap()
            }
        }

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
        app.launchArguments = ["-demoData"]
        app.launch()
        guard app.buttons["startWorkout"].waitForExistence(timeout: 30) else { return }
        app.buttons["startWorkout"].tap()
        guard app.buttons["logSet"].waitForExistence(timeout: 10) else { return }
        app.buttons["logSet"].tap()
        if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }
        app.buttons["logSet"].tap()
        if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }

        // Smith machine: plates per side and the bar weight.
        app.buttons["addMenu"].tap()
        if app.buttons["Add an exercise"].waitForExistence(timeout: 3) {
            app.buttons["Add an exercise"].tap()
            let field = app.textFields["exerciseSearch"]
            if field.waitForExistence(timeout: 5) {
                field.tap(); field.typeText("smith front squat\n")
                sleep(1)
                let smith = app.buttons["add-smith_front_squat"]
                if smith.waitForExistence(timeout: 5) {
                    if !smith.isHittable { app.swipeDown() }
                    smith.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    sleep(2)
                    shot("m17-after-add")
                }
            }
        }
        if app.textFields["exerciseSearch"].exists { app.swipeDown(velocity: .fast); sleep(1) }
        // Open the Smith exercise if it isn't the current one.
        for _ in 0..<8 where !app.otherElements["platesLine"].exists && !app.buttons["smithBarMenu"].exists {
            let name = app.staticTexts["Smith machine front squat"].firstMatch
            if name.exists && name.isHittable { name.tap(); sleep(1); break }
            app.swipeUp()
        }
        sleep(1)
        shot("m17-smith")
        if app.buttons["smithBarMenu"].exists {
            app.buttons["smithBarMenu"].tap(); sleep(1)
            shot("m18-smith-bar-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap(); sleep(1)
        }
        for _ in 0..<4 where !app.buttons["finishWorkout"].isHittable { app.swipeDown() }

        // Finish: summary with muscles worked.
        if app.buttons["finishWorkout"].exists {
            app.buttons["finishWorkout"].tap()
            let confirm = app.buttons["Finish workout"]
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            if app.buttons["summaryDone"].waitForExistence(timeout: 10) {
                sleep(1)
                shot("m20-summary")
                app.swipeUp(); sleep(1)
                shot("m21-summary-more")
                app.swipeUp(); sleep(1)
                shot("m22-summary-more2")
                app.buttons["summaryDone"].tap()
            }
        }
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

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
