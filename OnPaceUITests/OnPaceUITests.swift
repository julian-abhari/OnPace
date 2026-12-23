//
//  OnPaceUITests.swift
//  OnPaceUITests
//
//  Smoke tests over the DEBUG `-ui-*` launch arguments (see LaunchOptions.swift): in-memory sample data and
//  mock services, so nothing touches a real store, Health or the Watch.
//

import XCTest

final class OnPaceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = [], scenario: String = "sample", skipOnboarding: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-ui-scenario", scenario]
        if skipOnboarding { args.append("-ui-skip-onboarding") }
        app.launchArguments = args + extra
        app.launch()
        return app
    }

    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.tabBars.buttons[name] }

    // MARK: Tabs

    func testEachTabLoads() {
        let app = launch()
        let expectations: [(String, String)] = [
            ("Today", "Send to Watch"), ("Plan", "Plan"), ("Coach", "Coach"), ("Progress", "Progress"), ("Settings", "Settings"),
        ]
        for (name, marker) in expectations {
            let button = tab(app, name)
            XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) tab missing")
            button.tap()
            XCTAssertTrue(button.isSelected, "\(name) tab not selected")
            let found = app.staticTexts[marker].firstMatch.waitForExistence(timeout: 8) || app.buttons[marker].firstMatch.exists
                || app.navigationBars[marker].exists
            XCTAssertTrue(found, "\(name) tab did not show \(marker)")
        }
    }

    // MARK: Today

    func testTodayShowsSendToWatchAndSkipRemovesIt() {
        let app = launch()
        let send = app.buttons["Send to Watch"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isHittable)

        app.buttons["card-more-actions"].tap()
        app.buttons["Skip"].tap()
        // Confirmation dialog: the destructive Skip.
        let confirm = app.sheets.buttons["Skip"].exists ? app.sheets.buttons["Skip"] : app.buttons["Skip"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["Skipped"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send to Watch"].exists, "a skipped run must not offer Send to Watch")
        XCTAssertFalse(app.buttons["card-more-actions"].exists)
    }

    // MARK: Units

    func testUnitsApplyWithoutSave() {
        let app = launch()
        tab(app, "Settings").tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Profile'")).firstMatch.tap()
        let km = app.buttons["Kilometers, kg"]
        XCTAssertTrue(km.waitForExistence(timeout: 5))
        km.tap()
        tab(app, "Today").tap()
        let distance = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' km'")).firstMatch
        XCTAssertTrue(distance.waitForExistence(timeout: 5), "Today still shows miles")
    }

    // MARK: Accessibility sizes

    func testTodayKeepsItsControlsReachableAtAccessibilityTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-scenario", "sample", "-ui-skip-onboarding",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let send = app.buttons["Send to Watch"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        var swipes = 0
        while !send.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }   // the card is taller than the screen at this size
        XCTAssertTrue(send.isHittable, "Send to Watch unreachable at accessibility text size")
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        let more = app.buttons["More actions"]
        XCTAssertTrue(more.exists, "overflow menu needs a spoken label")
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
    }

    // MARK: Plan to Workout Detail

    func testPlanOpensWorkoutDetail() {
        let app = launch()
        tab(app, "Plan").tap()
        let day = app.buttons.matching(identifier: "day-card").firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        XCTAssertTrue(app.navigationBars["Details"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Structure"].firstMatch.exists || app.staticTexts["Why"].firstMatch.exists)
    }

    // MARK: Missed run sheet

    func testMissedRunSheetButtonsAreHittable() {
        let app = launch(["-ui-sheet", "missedRun"])
        let letGo = app.buttons["Let it go"]
        XCTAssertTrue(letGo.waitForExistence(timeout: 10))
        XCTAssertTrue(letGo.isHittable)
        let didIt = app.buttons["I did it"]
        XCTAssertTrue(didIt.exists && didIt.isHittable)
        XCTAssertTrue(app.buttons["Close"].isHittable)
    }

    func testSecondMissIsNotADeadEnd() {
        let app = launch(["-ui-sheet", "missedTwice"])
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        // Either a validated proposal with actions, or the normal options: never only a message.
        let actionable = app.buttons["Let it go"].exists || app.buttons["Accept"].exists || app.buttons["Apply"].exists
            || app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move' OR label CONTAINS 'Apply' OR label CONTAINS 'Accept'")).count > 0
        XCTAssertTrue(actionable, "second-miss screen has no action")
    }

    // MARK: Permission explainer

    func testPermissionExplainerClosesAndConnects() {
        let app = launch(["-ui-health", "undetermined"])
        let banner = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Match your runs'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        banner.tap()
        let notNow = app.buttons["Continue without it"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 5))
        notNow.tap()
        XCTAssertTrue(app.buttons["Send to Watch"].waitForExistence(timeout: 5), "sheet did not close")

        banner.tap()
        XCTAssertTrue(app.buttons["Connect Health"].waitForExistence(timeout: 5), "undetermined Health must offer a real connect action")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Send to Watch"].waitForExistence(timeout: 5))

        banner.tap()
        app.buttons["Connect Health"].tap()
        XCTAssertTrue(app.buttons["Send to Watch"].waitForExistence(timeout: 5), "connecting closes the sheet")
        XCTAssertFalse(banner.waitForExistence(timeout: 2), "the Health prompt goes away once connected")
    }

    // MARK: Onboarding

    func testOnboardingReachesThePreview() {
        let app = launch(scenario: "empty", skipOnboarding: false)
        let start = app.buttons["Get started"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()

        // Goals: pick a race. Only one back control (the bottom bar) once past the first step.
        let race = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Half Marathon'")).firstMatch
        XCTAssertTrue(race.waitForExistence(timeout: 5))
        race.tap()
        advance(app)
        advance(app)                    // fitness -> permissions
        XCTAssertEqual(app.buttons.matching(identifier: "Back").count, 1, "exactly one Back control")
        advance(app)                    // permissions -> preview
        XCTAssertTrue(app.staticTexts["Plan Preview"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Start Plan"].exists)
    }

    /// Replacing a running plan from the Plan Builder sheet: the confirmation must present from the sheet itself.
    func testReplacePlanConfirmationPresentsFromBuilderSheet() {
        let app = launch(["-ui-sheet", "planBuilder"])
        let race = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Half Marathon'")).firstMatch
        XCTAssertTrue(race.waitForExistence(timeout: 10))
        race.tap()
        advance(app)
        advance(app)
        let start = app.buttons["Start Plan"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let replace = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Replace'")).firstMatch
        XCTAssertTrue(replace.waitForExistence(timeout: 5), "confirmation dialog did not appear")
    }

    private func advance(_ app: XCUIApplication) {
        let next = app.buttons["Next"].exists ? app.buttons["Next"] : app.buttons["Continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isEnabled, "cannot advance")
        next.tap()
    }
}
