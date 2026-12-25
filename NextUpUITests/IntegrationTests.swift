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
        XCTAssertTrue(app.buttons["healthSettings"].waitForExistence(timeout: 5))
        app.buttons["healthSettings"].tap()
        XCTAssertTrue(app.navigationBars["Apple Health"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["welcomeRoutine-fullBody"].waitForExistence(timeout: 30))
        let welcomeDone = app.buttons["welcomeDone"]
        for _ in 0..<5 where !welcomeDone.isHittable { app.swipeUp() }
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
    private func startWithBench() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["addMenu"].waitForExistence(timeout: 10))
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        let field = app.textFields["exerciseSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("back extension")
        let bench = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["add-back_ext", "addNew-back_ext"])).firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 5))
        bench.tap()
        XCTAssertTrue(app.staticTexts["Back extension"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    func testSwapToBackExtensionMachineAfterBenchSet() {
        let app = startWithBench()
        app.buttons["logSet"].tap()
        app.endRest()
        let swap = app.buttons["swapExercise"]
        if !swap.isHittable { app.swipeDown() }
        swap.tap()
        let machine = app.buttons["swap-machine_back_ext"]
        XCTAssertTrue(machine.waitForExistence(timeout: 5))
        XCTAssertTrue(machine.isHittable)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Switch from bench to weight stack"
        shot.lifetime = .keepAlways
        add(shot)
        machine.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["machineNotes"].exists)
        XCTAssertTrue(app.buttons["typeWeight"].exists)
        app.buttons["logSet"].tap()
        app.endRest()
        app.buttons["finishWorkout"].tap()
        app.buttons["Finish workout"].tap()
        XCTAssertTrue(app.buttons["summaryDone"].waitForExistence(timeout: 10))
        let sets = app.buttons["whatYouDid"]
        for _ in 0..<5 where !sets.isHittable || sets.frame.maxY > app.buttons["summaryDone"].frame.minY { app.swipeUp() }
        sets.tap()
        XCTAssertTrue(app.staticTexts["Back extension"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Back extension machine"].exists)
    }

    @MainActor
    func testTapEquipmentNameUsesMachineAndSwitchesBack() {
        let app = startWithBench()
        app.buttons["gymButton"].tap()
        let back = app.buttons["equipmentGroup-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let use = app.buttons["useEquipment-backExtensionMachine"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        if !use.isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["useEquipment-backExtension"].exists)
        XCTAssertFalse(app.buttons["useEquipment-legPress"].exists)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Back machines"
        shot.lifetime = .keepAlways
        add(shot)
        use.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["logSet"].exists)
        app.buttons["swapExercise"].tap()
        let bench = app.buttons["swap-back_ext"]
        XCTAssertTrue(bench.waitForExistence(timeout: 5))
        bench.tap()
        XCTAssertTrue(app.staticTexts["Back extension"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["logSet"].exists)
    }

    @MainActor
    func testAddBackExtensionMachineFromSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["addMenu"].waitForExistence(timeout: 10))
        app.buttons["addMenu"].tap()
        app.buttons["Add an exercise"].tap()
        let field = app.textFields["exerciseSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("back extension machine")
        let result = app.buttons["addNew-machine_back_ext"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["machineNotes"].exists)
        XCTAssertTrue(app.buttons["logSet"].exists)
    }

    @MainActor
    func testNewCustomMachineOpensItsExerciseDuringWorkout() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["gymButton"].waitForExistence(timeout: 10))
        app.buttons["gymButton"].tap()
        let newMachine = app.buttons["newMachine"]
        XCTAssertTrue(newMachine.waitForExistence(timeout: 5))
        XCTAssertTrue(newMachine.isHittable)
        newMachine.tap()
        let name = app.textFields["machineName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("North back extension")
        app.buttons["saveMachine"].tap()
        let exercise = app.textFields["exerciseName"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 8))
        XCTAssertEqual(exercise.value as? String, "North back extension")
        app.buttons["saveExercise"].tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["North back extension"].exists)
        XCTAssertTrue(app.buttons["machineNotes"].exists)
    }

    @MainActor
    func testNewGymNeedsOnlyANameAndFindsAnyStation() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Gyms"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Gyms"].tap()
        app.buttons["Add a gym"].tap()
        let name = app.textFields["Gym name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches.count, 0)
        name.tap()
        name.typeText("Guest gym")
        app.navigationBars.buttons["Save"].tap()
        let train = app.buttons["Train here"]
        XCTAssertTrue(train.waitForExistence(timeout: 5))
        train.tap()
        app.tabBars.buttons["Today"].tap()
        app.buttons["startWorkout"].tap()
        let gym = app.buttons["gymButton"]
        XCTAssertTrue(gym.waitForExistence(timeout: 10))
        XCTAssertTrue(gym.label.contains("Guest gym"))
        gym.tap()
        let filter = app.buttons["equipmentGroup-back"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        XCTAssertFalse(app.staticTexts["RECENT AT GUEST GYM"].exists)
        let machine = app.buttons["useEquipment-backExtensionMachine"]
        XCTAssertTrue(machine.isHittable)
        machine.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
        // Newly added equipment is already last. Later must still show the next unfinished exercise.
        let swap = app.buttons["swapExercise"]
        let before = swap.label
        app.choose("Do this later", from: "addMenu")
        XCTAssertNotEqual(swap.label, before)
        XCTAssertTrue(app.buttons["logSet"].isHittable)
        let machineInPlan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back extension machine, exercise'"))
        XCTAssertEqual(machineInPlan.count, 1)
        machineInPlan.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFindEquipmentByMuscleAliasAndRecentSet() {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData"]
        app.launch()
        XCTAssertTrue(app.buttons["startWorkout"].waitForExistence(timeout: 30))
        app.buttons["startWorkout"].tap()
        XCTAssertTrue(app.buttons["gymButton"].waitForExistence(timeout: 10))
        app.buttons["gymButton"].tap()
        let back = app.buttons["equipmentGroup-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let field = app.textFields["equipmentSearch"]
        field.tap()
        field.typeText("lumbar")
        let use = app.buttons["useEquipment-backExtensionMachine"]
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["useEquipment-backExtension"].exists)
        XCTAssertEqual(app.switches.count, 0)
        use.tap()
        XCTAssertTrue(app.staticTexts["Back extension machine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["logSet"].exists)
        app.buttons["logSet"].tap()
        XCTAssertTrue(app.buttons["setRest"].waitForExistence(timeout: 5))
        app.buttons["gymButton"].tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(use.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'useEquipment-'")).firstMatch.identifier,
                       "useEquipment-backExtensionMachine")
        XCTAssertEqual(app.buttons.matching(identifier: "useEquipment-backExtensionMachine").count, 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Saved machine in Back"
        shot.lifetime = .keepAlways
        add(shot)
        use.tap()
        XCTAssertTrue(app.buttons["logSet"].waitForExistence(timeout: 5))
        let matching = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back extension machine, exercise'"))
        XCTAssertEqual(matching.count, 1)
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
