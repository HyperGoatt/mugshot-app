import XCTest

final class MugshotOnboardingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFirstLaunchVisitsEightStepsAndExposesAccountChoices() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-reduce-motion",
            "--ui-testing-first-launch-onboarding-design-qa"
        ]
        app.launch()

        let continueButton = app.buttons["mugshot.firstLaunch.continue"]
        let skipButton = app.buttons["mugshot.firstLaunch.accountSetup"]

        for step in 1...7 {
            XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
            XCTAssertTrue(skipButton.exists)
            XCTAssertTrue(continueButton.isHittable)
            XCTAssertGreaterThanOrEqual(continueButton.frame.height, 44)
            XCTAssertGreaterThanOrEqual(skipButton.frame.height, 44)
            let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Step \(step) of 8")).firstMatch
            XCTAssertTrue(progress.exists)
            attachScreenshot(named: "intro-\(step)")
            continueButton.tap()
        }

        XCTAssertTrue(app.buttons["mugshot.firstLaunch.createAccount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].exists)
        XCTAssertFalse(continueButton.exists)
        XCTAssertGreaterThanOrEqual(app.buttons["mugshot.firstLaunch.signIn"].frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["mugshot.firstLaunch.createAccount"].frame.height, 44)
        attachScreenshot(named: "intro-8")
    }

    @MainActor
    func testFirstLaunchPrivacyAndActionsAtAccessibilitySize() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-accessibility-xxxl", "--ui-testing-first-launch-onboarding-design-qa"
        ]
        app.launch()
        let next = app.buttons["mugshot.firstLaunch.continue"]
        let setup = app.buttons["mugshot.firstLaunch.accountSetup"]
        for step in 1...4 {
            XCTAssertTrue(next.waitForExistence(timeout: 4))
            XCTAssertTrue(app.staticTexts["Step \(step) of 8"].exists)
            let action = step == 4 ? setup : next
            if step == 4 {
                let disclosure = app.staticTexts.matching(NSPredicate(
                    format: "label CONTAINS %@", "tagged friends’ public profiles"
                )).firstMatch
                XCTAssertTrue(disclosure.exists)
                attachScreenshot(named: "intro-privacy-large-type")
            }
            for _ in 0..<8 where !action.isHittable {
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(action.isHittable)
            if step == 4 { attachScreenshot(named: "intro-privacy-actions") }
            action.tap()
        }
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Step 8 of 8"].exists)
    }

    @MainActor
    func testFirstLaunchSkipJumpsToAccountChoice() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-reduce-motion",
            "--ui-testing-first-launch-onboarding-design-qa"
        ]
        app.launch()

        let rotates = UIDevice.current.userInterfaceIdiom == .pad
        if rotates { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if rotates { XCUIDevice.shared.orientation = .portrait } }

        let skipButton = app.buttons["mugshot.firstLaunch.skip"]
        attachScreenshot(named: "intro-skip")
        XCTAssertTrue(skipButton.waitForExistence(timeout: 5))
        skipButton.tap()

        XCTAssertTrue(app.buttons["mugshot.firstLaunch.createAccount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].exists)
        XCTAssertFalse(app.buttons["mugshot.firstLaunch.continue"].exists)
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].isHittable)
        attachScreenshot(named: "intro-account-choice")
    }

    @MainActor
    func testCaptureEverySipOnboardingToursTheRealAppAndStartsGuidedSip() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-reduce-motion",
            "--ui-testing-signed-in-onboarding-design-qa"
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["Capture Every Sip"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Private by default · Yours to shape"].exists)
        attachScreenshot(named: "goal-1")

        app.buttons["mugshot.onboarding.primary"].tap()
        XCTAssertTrue(app.staticTexts["Every sip leaves a little map"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Your first Mugshot starts Private"].exists)
        attachScreenshot(named: "goal-2")

        app.buttons["mugshot.onboarding.primary"].tap()
        XCTAssertTrue(app.staticTexts["Let’s make Mugshot yours"].waitForExistence(timeout: 2))
        let nearby = app.buttons["mugshot.onboarding.goal.nearby"]
        XCTAssertEqual(nearby.value as? String, "Selected")

        let journal = app.buttons["mugshot.onboarding.goal.journal"]
        journal.tap()
        XCTAssertEqual(journal.value as? String, "Selected")
        XCTAssertEqual(nearby.value as? String, "Not selected")
        attachScreenshot(named: "goal-3")

        app.buttons["mugshot.onboarding.primary"].tap()
        let next = app.buttons["mugshot.productTour.next"]
        let skip = app.buttons["mugshot.productTour.skip"]
        for step in ["map", "feed", "saved", "journal"] {
            let title = app.staticTexts["mugshot.productTour.step.\(step)"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            attachScreenshot(named: "tour-\(step)")
            // XCTest can query the mounted tab behind a full-screen presentation.
            // It must stay selected and inaccessible to touches through the cover.
            let tab = app.buttons["mugshot.tab.\(step)"]
            XCTAssertEqual(tab.value as? String, "Selected")
            XCTAssertFalse(tab.isHittable)
            XCTAssertFalse(app.textFields["map.search.query"].isHittable)
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertEqual(next.label, "Next")
            XCTAssertEqual(skip.label, "Skip tour")
            XCTAssertTrue(skip.isHittable)
            XCTAssertTrue(next.isHittable)
            XCTAssertGreaterThanOrEqual(next.frame.height, 44)
            XCTAssertGreaterThanOrEqual(skip.frame.height, 44)
            next.tap()
        }
        let start = app.buttons["mugshot.productTour.startFirstSip"]
        let later = app.buttons["mugshot.productTour.later"]
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        XCTAssertTrue(later.isHittable)
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(app.staticTexts["mugshot.productTour.step.map"].label, "Save from Google Maps")
        XCTAssertGreaterThanOrEqual(start.frame.height, 44)
        XCTAssertGreaterThanOrEqual(later.frame.height, 44)
        attachScreenshot(named: "tour-share")

        app.buttons["mugshot.productTour.startFirstSip"].tap()
        XCTAssertTrue(app.staticTexts["Start with the scene"].waitForExistence(timeout: 3))
        XCTAssertFalse(start.exists)
        XCTAssertTrue(app.buttons["Stop first sip tips"].exists)
        attachScreenshot(named: "guided-sip")
        let stop = app.buttons["Stop first sip tips"]
        XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
        let drink = app.textFields["logASipV3.drinkName"]
        XCTAssertTrue(drink.isHittable)
        drink.tap()
        drink.typeText("First cortado")
        if !stop.isHittable { app.swipeDown() }
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 3))
        XCTAssertEqual(drink.value as? String, "First cortado")
        attachScreenshot(named: "guided-sip-dismissed")
    }

    @MainActor
    private func openTour(large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-signed-in-onboarding-design-qa"
        ]
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        for _ in 0..<3 {
            let next = app.buttons["mugshot.onboarding.primary"]
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(next.frame.height, 44)
            next.tap()
        }
        XCTAssertTrue(app.buttons["mugshot.productTour.next"].waitForExistence(timeout: 4))
        return app
    }

    @MainActor
    func testTourBackAndSkipKeepFeedAvailable() {
        let app = openTour()
        let back = app.buttons["mugshot.productTour.back"]
        let skip = app.buttons["mugshot.productTour.skip"]
        let next = app.buttons["mugshot.productTour.next"]
        next.tap()
        XCTAssertEqual(app.staticTexts["mugshot.productTour.step.feed"].label, "Feed")
        back.tap()
        XCTAssertEqual(app.staticTexts["mugshot.productTour.step.map"].label, "Your cafe map")
        XCTAssertGreaterThanOrEqual(back.frame.height, 44)
        back.tap()
        let primary = app.buttons["mugshot.onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["mugshot.onboarding.goal.nearby"].isSelected)
        primary.tap()
        XCTAssertTrue(skip.waitForExistence(timeout: 4))
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
    }

    @MainActor
    func testTourAtAccessibilitySizeCanFinishLater() {
        let app = openTour(large: true)
        let next = app.buttons["mugshot.productTour.next"]
        let later = app.buttons["mugshot.productTour.later"]
        for step in ["map", "feed", "saved", "journal", "share"] {
            let action = step == "share" ? later : next
            XCTAssertTrue(action.waitForExistence(timeout: 4))
            if step == "map" {
                let title = app.staticTexts["mugshot.productTour.step.map"]
                XCTAssertGreaterThan(title.frame.height, 45, "The cover needs to inherit accessibility text.")
                attachScreenshot(named: "tour-large-type")
            }
            for _ in 0..<8 where !action.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(action.isHittable)
            if step == "share" { attachScreenshot(named: "tour-later-large-type") }
            action.tap()
        }
        XCTAssertTrue(later.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
        XCTAssertFalse(app.buttons["Stop first sip tips"].exists)
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let tree = XCTAttachment(string: XCUIApplication().debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
