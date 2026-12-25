import XCTest

/// Drives the real app in the iPhone simulator through the main flow and saves a
/// screenshot of every step. Uses sample data held in memory (`-demoData`).
final class WalkthroughTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMainFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()

        // Today: offers the next day in the rotation.
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["startWorkout"].exists)
        shot("01-today")

        // Start the workout: first set is pre-filled and ready to confirm.
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["WARM-UP FIRST"].exists)
        shot("02-logging")

        // Finer weight steps: 2.5 lb.
        app.openWeightSteps()
        let fine = app.buttons["2.5 lb steps"]
        XCTAssertTrue(fine.waitForExistence(timeout: 5))
        fine.tap()

        // Machine busy: do this exercise later. The next one comes up and this one moves to the end.
        let swap = app.buttons["swapExercise"]
        XCTAssertTrue(swap.isHittable)
        let firstExercise = swap.label
        app.buttons["doLater"].tap()
        XCTAssertNotEqual(swap.label, firstExercise)
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 5))
        shot("02a-later")

        // One-tap swap to an equivalent exercise.
        app.buttons["swapExercise"].tap()
        XCTAssertTrue(app.staticTexts["BEST MATCH"].waitForExistence(timeout: 5))
        shot("03-swap")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'swap-'")).firstMatch.tap()

        // Log a set with one tap: the rest timer starts by itself.
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 5))
        app.buttons["One more rep"].tap()
        app.buttons["logSet"].tap()
        XCTAssertTrue(app.staticTexts["REST"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["setRest"].isHittable)
        let extend = app.buttons["Add 15 seconds of rest"]
        XCTAssertTrue(extend.isHittable)
        extend.tap()
        shot("04-rest-timer")
        app.endRest()
        app.buttons["logSet"].tap()

        // Finish early: summary explains the session in plain language.
        app.buttons["finishWorkout"].tap()
        let confirm = app.buttons["Finish workout"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["WHAT IT MEANS"].exists)
        shot("05-summary")

        // Fix a set after the fact: the summary updates.
        let edit = app.buttons["editWorkout"]
        for _ in 0..<5 where !edit.isHittable || edit.frame.maxY > app.buttons["summaryDone"].frame.minY { app.swipeUp() }
        edit.tap()
        let firstSet = app.buttons.matching(identifier: "editSetRow").firstMatch
        XCTAssertTrue(firstSet.waitForExistence(timeout: 5))
        firstSet.tap()
        app.buttons["One more rep"].tap()
        shot("05a-edit")
        app.buttons["editSetOK"].tap()
        app.buttons["editDone"].tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 5))

        // Keep going after Finish: the workout reopens to add more, then finishes again.
        let keepGoing = app.buttons["keepGoing"]
        // Scroll until the button is clear of the Done bar pinned at the bottom.
        for _ in 0..<5 where !keepGoing.isHittable || keepGoing.frame.maxY > app.buttons["summaryDone"].frame.minY {
            app.swipeUp()
        }
        shot("05c-before-keep-going")
        keepGoing.tap()
        XCTAssertTrue(app.buttons["finishWorkout"].waitForExistence(timeout: 10))
        shot("05b-reopened")
        app.buttons["finishWorkout"].tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
        app.buttons["summaryDone"].tap()

        // Today now offers the following day and counts the workout toward the week.
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 10))
        shot("06-today-after")

        // Progress: strength chart, weekly volume, records, calendar, recap.
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["ESTIMATED STRENGTH"].waitForExistence(timeout: 10))
        shot("07-progress")
        app.swipeUp()
        shot("08-progress-more")
        app.swipeUp()
        shot("09-progress-calendar")

        // Gyms: equipment per gym.
        app.tabBars.buttons["Gyms"].tap()
        XCTAssertTrue(app.buttons["Harbor Fitness"].waitForExistence(timeout: 10))
        shot("10-gyms")
        app.buttons["Harbor Fitness"].tap()
        shot("11-second-gym")
    }

    /// Make an exercise on a machine that is not on the built-in list, in the middle of a workout.
    @MainActor
    func testCreateOwnExerciseAndMachine() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))

        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        XCTAssertTrue(app.buttons["createExercise"].waitForExistence(timeout: 5))
        app.buttons["createExercise"].tap()

        let name = app.textFields["exerciseName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Glute kickback")

        // A machine that is not on the list.
        app.buttons["newMachine"].tap()
        let machine = app.textFields["machineName"]
        XCTAssertTrue(machine.waitForExistence(timeout: 5))
        machine.tap()
        machine.typeText("Matrix glute machine")
        shot("12-new-machine")
        app.buttons["saveMachine"].tap()

        XCTAssertTrue(app.buttons["saveExercise"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Matrix glute machine"].waitForExistence(timeout: 5))
        shot("13-new-exercise")
        app.buttons["saveExercise"].tap()

        // Straight into the workout, ready to log.
        XCTAssertTrue(app.staticTexts["Glute kickback"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["logSet"].exists)
        shot("14-own-exercise-in-workout")
        app.buttons["logSet"].tap()

        // The gym now lists the new machine.
        app.endRest()
        app.buttons["addMenu"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Equipment at'")).firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Matrix glute machine'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        shot("15-gym-has-new-machine")
    }

    /// Switch to a ready-made routine, then add a day of your own to it.
    @MainActor
    func testChangeRoutine() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))

        app.choose("Edit my routine", from: "changeMenu")
        XCTAssertTrue(app.buttons["addDay"].waitForExistence(timeout: 5))
        shot("16-routine")
        let ppl = app.buttons["preset-ppl"]
        for _ in 0..<4 where !(ppl.exists && ppl.isHittable) { app.swipeUp() }
        app.buttons["preset-ppl"].tap()
        app.buttons["Use this routine"].tap()
        for _ in 0..<4 where !app.buttons["day-1"].isHittable { app.swipeDown() }
        XCTAssertTrue(app.staticTexts["Push"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Legs"].exists)

        // A fourth day of your own, with one exercise.
        app.buttons["addDay"].tap()
        XCTAssertTrue(app.buttons["day-4"].waitForExistence(timeout: 5))
        app.buttons["day-4"].tap()
        let name = app.textFields["dayName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.press(forDuration: 1.2)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        name.typeText("Arms")
        app.buttons["addToDay"].tap()
        search(app, "dumbell curl")
        XCTAssertTrue(app.buttons["add-db_curl"].waitForExistence(timeout: 5))
        shot("17a-search-typo")
        app.buttons["add-db_curl"].tap()
        XCTAssertTrue(app.buttons["addToDay"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Dumbbell curl"].exists)
        shot("17-day-editor")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        shot("18-routine-changed")
        app.buttons["Done"].tap()

        // Today now follows the new routine: four days, starting with Push.
        XCTAssertTrue(app.staticTexts["Push"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["NEXT UP · DAY 1 OF 4"].exists || app.staticTexts["Next up · day 1 of 4"].exists)
        shot("19-today-new-routine")
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Push"].exists)
    }

    /// An exercise you made that the app now has built in: switch to the built-in one.
    @MainActor
    func testSwitchOwnExerciseToBuiltIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 30))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["workoutSettings"].waitForExistence(timeout: 5))
        app.buttons["workoutSettings"].tap()

        // The row is far down a lazy form, so it only exists once scrolled to. Let the sheet settle first.
        sleep(1)
        let custom = app.buttons["customList"]
        // A tap during scroll momentum can be swallowed: scroll to the row, let it settle, tap,
        // and try again (up to three times) until the list opens.
        let create = app.buttons["Create an exercise"]
        for _ in 0..<3 where !create.exists {
            // Same scroll as before (isHittable can stay false for this row even when it is on screen).
            for _ in 0..<6 where !custom.isHittable { app.swipeUp() }
            sleep(1)
            if custom.exists { custom.tap() }
            _ = create.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let name = app.textFields["exerciseName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Preacher curl\n")
        let muscle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Main muscle'")).firstMatch
        XCTAssertTrue(muscle.waitForExistence(timeout: 5))
        muscle.tap()
        app.buttons["Biceps"].tap()
        app.buttons["saveExercise"].tap()

        let useBuiltIn = app.buttons["useBuiltIn-ez_preacher"]
        XCTAssertTrue(useBuiltIn.waitForExistence(timeout: 5))
        shot("20-switch-to-built-in")
        useBuiltIn.tap()
        app.buttons["Use built-in"].tap()
        XCTAssertFalse(useBuiltIn.waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Preacher curl"].exists)
    }

    /// Mid-workout: see which gym this is, and use equipment that was not ticked for it before.
    @MainActor
    func testUseNewEquipmentMidWorkout() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))

        // The gym shows at the top and opens its equipment.
        XCTAssertTrue(app.buttons["gymButton"].exists)
        shot("21-gym-in-workout")
        app.buttons["gymButton"].tap()
        XCTAssertTrue(app.navigationBars.staticTexts["Iron Works equipment"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        // Add an exercise for equipment this gym does not have ticked yet: it is ticked and added.
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        search(app, "ez preacher")
        let preacher = app.buttons["addNew-ez_preacher"]
        XCTAssertTrue(preacher.waitForExistence(timeout: 5))
        shot("22-add-unticked")
        preacher.tap()
        XCTAssertTrue(app.staticTexts["EZ-bar preacher curl"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["logSet"].exists)
        shot("23-new-equipment-in-workout")
    }

    /// Two workouts on one day: the calendar asks which to open, and the chart's dates do not repeat.
    @MainActor
    func testTwoWorkoutsOneDay() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        for _ in 0..<2 {
            XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
            app.buttons["startWorkout"].tap()
            XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
            app.buttons["logSet"].tap()
            app.endRest()
            app.buttons["finishWorkout"].tap()
            let confirm = app.buttons["Finish workout"]
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
            app.buttons["summaryDone"].tap()
        }
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["ESTIMATED STRENGTH"].waitForExistence(timeout: 10))
        shot("24-chart-dates")
        // Tapping the newest point opens the workout it came from.
        let chart = app.otherElements["strengthChart"].exists ? app.otherElements["strengthChart"] : app.images["strengthChart"]
        if chart.exists {
            chart.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 5))
            shot("24b-point-opens-workout")
            app.buttons["summaryDone"].tap()
        } else {
            XCTFail("Strength chart not found")
        }
        let today = app.buttons.matching(NSPredicate(format: "label CONTAINS '2 workouts'")).firstMatch
        for _ in 0..<6 where !today.isHittable { app.swipeUp() }
        shot("25-calendar-two-workouts")
        today.tap()
        XCTAssertTrue(app.staticTexts["Which workout?"].waitForExistence(timeout: 5))
        shot("26-which-workout")
        app.buttons.matching(NSPredicate(format: "label CONTAINS ' set'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 5))
    }

    /// Muscle tags, form tips, the same-job warning, muscles worked and weekly sets.
    @MainActor
    func testMuscleFeatures() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["showMuscles"].waitForExistence(timeout: 30))
        app.buttons["showMuscles"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tag-'")).firstMatch.waitForExistence(timeout: 5))
        shot("30-muscle-tags")

        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        let form = app.buttons["formToggle"]
        for _ in 0..<4 where !form.isHittable { app.swipeUp() }
        sleep(1) // let the scroll settle so the tap lands on the toggle
        form.tap()
        // A tap during scroll momentum can be swallowed; one more try before failing.
        if !app.buttons["watchYouTube"].waitForExistence(timeout: 3) { form.tap() }
        XCTAssertTrue(app.buttons["watchYouTube"].waitForExistence(timeout: 5))
        shot("31-form-tips")

        // Chest press machine does the same job as the dumbbell bench press already in the workout.
        app.swipeDown()
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        search(app, "chest press machine")
        let press = app.buttons["add-machine_chest_press"]
        XCTAssertTrue(press.waitForExistence(timeout: 5))
        XCTAssertTrue(press.label.contains("Same job as"), press.label)
        shot("32-add-sheet-warning")
        press.tap()
        XCTAssertTrue(app.otherElements["overlapCard"].waitForExistence(timeout: 10) || app.buttons["overlapSwap"].waitForExistence(timeout: 2))
        shot("33-overlap-card")

        app.buttons["logSet"].tap()
        app.endRest()
        app.buttons["finishWorkout"].tap()
        let confirm = app.buttons["Finish workout"]
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
        let worked = app.buttons["musclesToggle"]
        for _ in 0..<4 where !worked.isHittable || worked.frame.maxY > app.buttons["summaryDone"].frame.minY { app.swipeUp() }
        worked.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'worked-'")).firstMatch
            .waitForExistence(timeout: 5))
        shot("34-muscles-worked")
        app.buttons["summaryDone"].tap()

        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["ESTIMATED STRENGTH"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["STILL TO HIT THIS WEEK"].exists)
        app.swipeUp()
        shot("35-weekly-sets")
    }

    /// Back & biceps pairs a seated cable row with a one-arm dumbbell row: different enough, so no heads-up,
    /// and Edit today says how they differ. Adding a barbell row (same job as the dumbbell row) brings the
    /// heads-up and Keep both back. Also: tap-to-open tags and Undo.
    @MainActor
    func testEditTodayAndKeepBoth() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        // Demo workouts start fresh, but "Keep both" persists across launches.
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 30))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["workoutSettings"].waitForExistence(timeout: 5))
        app.buttons["workoutSettings"].tap()
        XCTAssertTrue(app.navigationBars["Workout"].waitForExistence(timeout: 5))
        let reset = app.buttons["resetKeptPairs"]
        for _ in 0..<6 {
            if reset.exists && reset.isHittable { break }
            app.swipeUp()
        }
        if reset.exists {
            reset.tap()
            XCTAssertTrue(reset.waitForNonExistence(timeout: 5))
        }
        app.navigationBars["Workout"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].buttons["Done"].waitForExistence(timeout: 5))
        app.navigationBars["Settings"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.choose("Back & biceps", from: "changeMenu")
        XCTAssertTrue(app.buttons["showMuscles"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tag-biceps"].exists, "Tags stay closed until asked for")

        app.buttons["showMuscles"].tap()
        XCTAssertTrue(app.buttons["tag-biceps"].waitForExistence(timeout: 5))
        app.buttons["tag-biceps"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Brachialis'")).firstMatch.waitForExistence(timeout: 5))
        shot("40-tag-open")

        app.buttons["editToday"].tap()
        let row = app.buttons["todayRow-db_row"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Pairs well with Seated cable row"), row.label)
        shot("41-edit-today")
        row.swipeLeft()
        app.buttons["Delete"].tap()
        app.buttons["todayDone"].tap()
        XCTAssertTrue(app.buttons["undoToday"].waitForExistence(timeout: 5))
        shot("42-changed-for-today")
        app.buttons["undoToday"].tap()

        app.choose("Edit today's exercises", from: "changeMenu")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Undo should restore the dumbbell row")
        XCTAssertTrue(app.buttons["todayAdd"].waitForExistence(timeout: 5))
        app.buttons["todayAdd"].tap()
        search(app, "barbell row")
        let barbellRow = app.buttons["add-bb_row"]
        XCTAssertTrue(barbellRow.waitForExistence(timeout: 5))
        XCTAssertTrue(barbellRow.label.contains("Same job as"), barbellRow.label)
        barbellRow.tap()
        let keep = app.buttons["todayKeepBoth"].firstMatch
        for _ in 0..<4 where !(keep.exists && keep.isHittable) { app.swipeUp() }
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        shot("43-same-job")
        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 5))
        shot("44-kept-both")
        app.buttons["todayDone"].tap()
    }

    /// Screen polish: the workout screen, rest timer and Today, at the normal text size and
    /// at a large accessibility text size. CI also runs this on the smallest iPhone it has.
    @MainActor
    func testScreenPolish() {
        for (label, size) in [("normal", ""), ("large-text", "UICTContentSizeCategoryAccessibilityL")] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData"] + (size.isEmpty ? [] : ["-UIPreferredContentSizeCategoryName", size])
            app.launch()
            XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
            shot("50-\(label)-today")
            app.swipeUp()
            shot("51-\(label)-today-scrolled")

            // Optional exercises share Log cardio's line, and open under it.
            let optional = app.buttons["optionalExercises"], cardio = app.buttons["logCardio"]
            for _ in 0..<4 where !(optional.exists && optional.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(optional.isHittable && cardio.exists)
            if label == "normal" {
                XCTAssertEqual(optional.frame.midY, cardio.frame.midY, accuracy: 1, "They should share one line")
            }
            XCTAssertLessThanOrEqual(optional.frame.maxX, app.frame.maxX - 16, "It must stay on the screen at \(label) size")
            optional.tap()
            let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label ENDSWITH 'to today\\'s workout'")).firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            for _ in 0..<4 where !add.isHittable { app.swipeUp(velocity: .slow) }
            add.tap()
            XCTAssertTrue(optional.label.contains("1 added"), optional.label)
            shot("51-\(label)-today-optional-open")
            let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove ' AND label ENDSWITH 'from today\\'s workout'")).firstMatch
            remove.tap()
            for _ in 0..<4 where !optional.isHittable { app.swipeDown(velocity: .slow) }
            optional.tap()
            let start = app.buttons["startWorkout"]
            for _ in 0..<6 where !start.isHittable { app.swipeDown() }
            for _ in 0..<4 where !start.isHittable { app.swipeUp(velocity: .slow) }

            app.buttons["startWorkout"].tap()
            XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
            shot("52-\(label)-logging")
            let done = app.staticTexts["currentExercise"].firstMatch.label
            let log = app.buttons["logSet"]
            func checkLogButton() {
                XCTAssertTrue(log.isHittable, "Log set must be tappable without scrolling at \(label) size")
                XCTAssertLessThanOrEqual(log.frame.maxY, app.frame.maxY - 20, "Keep the full button above the home indicator")
            }
            checkLogButton()
            if !size.isEmpty {
                // A wider number can cause the unit to wrap and push Log set off a short screen.
                let weight = app.buttons["typeWeight"]
                XCTAssertTrue(weight.isHittable)
                weight.tap()
                let field = app.alerts.textFields.firstMatch
                XCTAssertTrue(field.waitForExistence(timeout: 5))
                field.tap()
                field.typeText("127.5")
                // UIKit can expose the same alert action as both a parent and child button.
                app.alerts.buttons.matching(identifier: "setTypedWeight").firstMatch.tap()
                XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
                XCTAssertTrue(weight.label.hasPrefix("Weight: 127.5 "))
                shot("52-large-text-decimal")
                checkLogButton()
            }
            log.tap()
            XCTAssertTrue(app.staticTexts["REST"].waitForExistence(timeout: 5))
            shot("53-\(label)-rest")
            app.endRest()
            // A few sets in: the current set should still be near the top.
            for _ in 0..<2 where app.buttons["logSet"].waitForExistence(timeout: 3) {
                app.buttons["logSet"].tap()
                if app.buttons["setRest"].waitForExistence(timeout: 3) { app.endRest() }
            }
            sleep(1) // let the rest timer finish sliding away
            shot("54-\(label)-later-set")

            // Progress opens on the exercise just done, not on the biggest or most frequent lift.
            app.buttons["finishWorkout"].tap()
            let confirm = app.buttons["Finish workout"]
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
            app.buttons["summaryDone"].tap()
            app.tabBars.buttons["Progress"].tap()
            let shown = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Exercise shown: '")).firstMatch
            XCTAssertTrue(shown.waitForExistence(timeout: 10))
            XCTAssertTrue(shown.label.hasPrefix("Exercise shown: \(done)"), "\(shown.label) should be \(done)")
            shot("55-\(label)-progress")
            app.swipeUp()
            shot("56-\(label)-progress-sets")

            // Gyms lists only what has been used; everything else is behind Browse all equipment.
            app.tabBars.buttons["Gyms"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'station-'")).firstMatch.waitForExistence(timeout: 10))
            shot("70-\(label)-gyms")
            app.terminate()
        }

        // A saved machine note wraps beside Swap and Later instead of pushing Log set down.
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.choose("Back & biceps", from: "changeMenu")
        app.buttons["startWorkout"].tap()
        let note = app.buttons["machineNotes"], swap = app.buttons["swapExercise"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Seat 4, back pad 2")
        app.alerts.buttons.matching(NSPredicate(format: "label == 'Save'")).firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(note.label.contains("Seat 4, back pad 2"), note.label)
        XCTAssertEqual(note.frame.midY, swap.frame.midY, accuracy: 6, "The note should stay on the buttons' line")
        XCTAssertTrue(app.buttons["logSet"].isHittable)
        shot("59-saved-machine-note")
    }

    /// The strength chart's dates at larger text, on a lift with sessions close together. The rule is unit tested; this is to look at.
    @MainActor
    func testChartDatesAtLargerText() {
        for (label, size) in [("xxl", "UICTContentSizeCategoryXXL"), ("large-text", "UICTContentSizeCategoryAccessibilityL")] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            XCTAssertTrue(app.tabBars.buttons["Progress"].waitForExistence(timeout: 30))
            app.tabBars.buttons["Progress"].tap()
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Exercise shown: '")).firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 10))
            shot("57-\(label)-chart-latest")
            picker.tap()
            let pulldown = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat pulldown'")).firstMatch
            // At larger text the menu is longer than the screen.
            for _ in 0..<6 where !(pulldown.exists && pulldown.isHittable) {
                app.collectionViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(pulldown.waitForExistence(timeout: 5))
            pulldown.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Exercise shown: Lat pulldown'")).firstMatch.waitForExistence(timeout: 5))
            shot("58-\(label)-chart-pulldown")
            app.terminate()
        }
    }

    /// The iPhone's very largest text: titles stay on one line instead of splitting ("Progre/ss").
    /// The workout and summary are saved as screenshots to look at; nothing here checks their words.
    @MainActor
    func testLargestText() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Progress"].waitForExistence(timeout: 30))
        shot("60-largest-today")
        for tab in ["Progress", "Gyms", "Today"] {
            app.tabBars.buttons[tab].tap()
            let title = app.staticTexts[tab].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 10))
            XCTAssertLessThan(title.frame.height, 90, "\(tab) must stay on one line")
            shot("61-largest-\(tab.lowercased())")
        }
        let start = app.buttons["startWorkout"]
        for _ in 0..<8 where !start.isHittable { app.swipeUp(velocity: .slow) }
        start.tap()
        let log = app.buttons["logSet"]
        XCTAssertTrue(log.waitForExistence(timeout: 10))
        shot("62-largest-logging")
        for _ in 0..<5 where !log.isHittable { app.swipeUp(velocity: .slow) }
        log.tap()
        app.endRest()
        app.swipeUp()
        shot("63-largest-logged-set")
        app.buttons["finishWorkout"].tap()
        let confirm = app.buttons["Finish workout"]
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
        shot("64-largest-summary")
        app.swipeUp()
        shot("65-largest-summary-lower")
        let muscles = app.descendants(matching: .any)["musclesWorked"].firstMatch
        for _ in 0..<6 where !muscles.isHittable { app.swipeUp(velocity: .slow) }
        app.buttons["musclesToggle"].tap()
        shot("66-largest-muscles")
    }

    /// What this build added to the workout and finish screens, at normal and larger text:
    /// Undo after un-checking a set, removing and adding a set, a note, and "My gym doesn't have this".
    @MainActor
    func testNewWorkoutControls() {
        for (label, size) in [("normal", ""), ("large-text", "UICTContentSizeCategoryAccessibilityL")] {
            let app = XCUIApplication()
            app.launchArguments = ["-demoData", "-weightUnit", "lb"] + (size.isEmpty ? [] : ["-UIPreferredContentSizeCategoryName", size])
            app.launch()
            XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
            app.buttons["changeMenu"].tap()
            XCTAssertTrue(app.buttons["Edit today's exercises"].waitForExistence(timeout: 5))
            shot("71-\(label)-change-menu")
            app.buttons["Back & biceps"].tap()
            app.buttons["startWorkout"].tap()
            let log = app.buttons["logSet"]
            XCTAssertTrue(log.waitForExistence(timeout: 10))

            app.buttons["addMenu"].tap()
            XCTAssertTrue(app.buttons["Add a note"].waitForExistence(timeout: 5))
            shot("72-\(label)-more-menu")
            app.buttons["Add a note"].tap()
            let note = app.alerts.textFields.firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: 5))
            note.tap()
            note.typeText("Elbows down")
            app.alerts.buttons.matching(NSPredicate(format: "label == 'Save'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["exerciseNote"].waitForExistence(timeout: 5))

            // Un-check a logged set, then put it back with Undo.
            log.tap()
            app.endRest()
            let done = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1 done'")).firstMatch
            for _ in 0..<6 where !(done.exists && done.isHittable) { app.swipeDown(velocity: .slow) }
            shot("73-\(label)-logged-set")
            done.tap()
            let undo = app.buttons["undoUnlog"]
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            shot("74-\(label)-undo")
            undo.tap()
            XCTAssertTrue(done.waitForExistence(timeout: 5), "Undo logs the set again")

            // One set more, then one fewer.
            let add = app.buttons["addSet"], remove = app.buttons["removeSet"]
            let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] 'set 2 of [0-9]+'")).firstMatch
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            let planned = count.label
            for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp(velocity: .slow) }
            add.tap()
            XCTAssertNotEqual(count.label, planned, "Add a set")
            for _ in 0..<6 where !(remove.exists && remove.isHittable) { app.swipeUp(velocity: .slow) }
            remove.tap()
            XCTAssertEqual(count.label, planned, "Remove a set")

            // Un-check again and swap while Undo is up: the bar must go with the set.
            for _ in 0..<6 where !(done.exists && done.isHittable) { app.swipeDown(velocity: .slow) }
            done.tap()
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            let swap = app.buttons["swapExercise"]
            for _ in 0..<6 where !swap.isHittable { app.swipeDown(velocity: .slow) }
            swap.tap()
            let match = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'swap-'")).firstMatch
            XCTAssertTrue(match.waitForExistence(timeout: 5))
            match.tap()
            XCTAssertTrue(log.waitForExistence(timeout: 5))
            XCTAssertTrue(undo.waitForNonExistence(timeout: 3))

            // The gym lacks this machine: one tap swaps in the closest thing it has.
            for _ in 0..<6 where !swap.isHittable { app.swipeDown(velocity: .slow) }
            let before = swap.label
            let later = app.buttons["doLater"]
            for _ in 0..<4 where !later.isHittable { app.swipeUp(velocity: .slow) }
            later.tap()
            for _ in 0..<6 where !swap.isHittable { app.swipeDown(velocity: .slow) }
            XCTAssertNotEqual(swap.label, before)
            let next = swap.label
            swap.tap()
            let missing = app.buttons["gymMissing"]
            for _ in 0..<6 where !(missing.exists && missing.isHittable) { app.swipeUp() }
            XCTAssertTrue(missing.waitForExistence(timeout: 5))
            shot("75-\(label)-gym-missing")
            missing.tap()
            XCTAssertTrue(log.waitForExistence(timeout: 5))
            XCTAssertNotEqual(swap.label, next)

            // The only logged set was un-checked above, and a workout with none is thrown away.
            log.tap()
            app.endRest()
            app.buttons["finishWorkout"].tap()
            let confirm = app.buttons["Finish workout"]
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
            shot("76-\(label)-finish")
            app.swipeUp()
            shot("77-\(label)-finish-lower")
            app.terminate()
        }
    }

    /// Settings pages and the first-run screen, at normal and larger text.
    @MainActor
    func testSettingsPagesAndFirstRun() {
        for (label, size) in [("normal", ""), ("large-text", "UICTContentSizeCategoryAccessibilityL")] {
            let text = size.isEmpty ? [] : ["-UIPreferredContentSizeCategoryName", size]
            let app = XCUIApplication()
            app.launchArguments = ["-demoData"] + text
            app.launch()
            XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 30))
            app.buttons["Settings"].tap()
            XCTAssertTrue(app.buttons["routine"].waitForExistence(timeout: 5))
            shot("78-\(label)-settings")
            for (id, title) in [("routine", "Routine"), ("workoutSettings", "Workout"), ("coachSettings", "Coach"),
                                ("healthSettings", "Apple Health"), ("dataSettings", "Your data")] {
                let row = app.buttons[id]
                for _ in 0..<3 where !(row.exists && row.isHittable) { app.swipeUp() }
                row.tap()
                XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), title)
                shot("79-\(label)-\(id)")
                app.navigationBars[title].buttons.element(boundBy: 0).tap()
                XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            }
            app.terminate()

            app.launchArguments = ["-demoData", "-setupPreview"] + text
            app.launch()
            let choice = app.buttons["welcomeRoutine-upperLower"]
            XCTAssertTrue(choice.waitForExistence(timeout: 30))
            XCTAssertTrue(app.buttons["welcomeRoutine-fullBody"].isSelected, "Three days a week suggests full body")
            shot("79-\(label)-welcome")
            for _ in 0..<4 where !choice.isHittable { app.swipeUp() }
            choice.tap()
            XCTAssertTrue(choice.isSelected)
            let done = app.buttons["welcomeDone"]
            for _ in 0..<6 where !done.isHittable { app.swipeUp() }
            shot("79-\(label)-welcome-lower")
            done.tap()
            XCTAssertTrue(app.staticTexts["Upper body"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }

    /// The library: open a muscle group, then search.
    @MainActor
    func testExerciseLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 10))
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        XCTAssertTrue(app.textFields["exerciseSearch"].waitForExistence(timeout: 5))
        shot("60-library-home")
        app.buttons["group-legs"].tap()
        XCTAssertTrue(app.buttons["filter-Machine"].waitForExistence(timeout: 5))
        shot("61-library-legs")
        app.buttons["filter-Machine"].tap()
        shot("62-library-legs-machines")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        search(app, "lat pull down")
        XCTAssertTrue(app.buttons["add-lat_pulldown"].waitForExistence(timeout: 5))
        shot("63-library-search")
    }

    @MainActor
    private func search(_ app: XCUIApplication, _ text: String) {
        let field = app.textFields["exerciseSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIApplication {
    /// Ends the rest countdown early with End rest on the rest bar.
    /// The first tap can land while the bar is still sliding up, so it tries up to three times.
    func endRest() {
        let end = buttons["endRest"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        for _ in 0..<3 where end.exists {
            end.tap()
            _ = end.waitForNonExistence(timeout: 2)
        }
        XCTAssertFalse(end.exists)
    }

    /// Opens a menu and picks one of its items.
    func choose(_ item: String, from menu: String) {
        XCTAssertTrue(buttons[menu].waitForExistence(timeout: 5))
        buttons[menu].tap()
        let choice = buttons[item]
        XCTAssertTrue(choice.waitForExistence(timeout: 5), item)
        choice.tap()
    }

    /// The weight steps are a submenu of the workout's more menu.
    func openWeightSteps() {
        buttons["addMenu"].tap()
        let steps = buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight steps'")).firstMatch
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        steps.tap()
    }
}
