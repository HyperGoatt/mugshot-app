import XCTest

/// DEBUG design-preview entry points. Release does not require this onboarding;
/// these journeys prove the preview components and their tab-shell handoff.
final class MugshotOnboardingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFirstLaunchMarketingOnboardingShowsAllEightApprovedScreens() throws {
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
            attachScreenshot(named: "First Launch \(step) of 8")
            continueButton.tap()
        }

        XCTAssertTrue(app.buttons["mugshot.firstLaunch.createAccount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].exists)
        XCTAssertFalse(continueButton.exists)
        attachScreenshot(named: "First Launch 8 of 8")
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

        let skipButton = app.buttons["mugshot.firstLaunch.skip"]
        XCTAssertTrue(skipButton.waitForExistence(timeout: 5))
        skipButton.tap()

        XCTAssertTrue(app.buttons["mugshot.firstLaunch.createAccount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.firstLaunch.signIn"].exists)
        XCTAssertFalse(app.buttons["mugshot.firstLaunch.continue"].exists)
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
        attachScreenshot(named: "Onboarding 1 - Capture Every Sip")

        app.buttons["mugshot.onboarding.primary"].tap()
        XCTAssertTrue(app.staticTexts["Every sip leaves a little map"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Your first Mugshot starts Private"].exists)
        attachScreenshot(named: "Onboarding 2 - Every sip leaves a map")

        app.buttons["mugshot.onboarding.primary"].tap()
        XCTAssertTrue(app.staticTexts["Let’s make Mugshot yours"].waitForExistence(timeout: 2))
        let nearby = app.buttons["mugshot.onboarding.goal.nearby"]
        XCTAssertEqual(nearby.value as? String, "Selected")

        let journal = app.buttons["mugshot.onboarding.goal.journal"]
        journal.tap()
        XCTAssertEqual(journal.value as? String, "Selected")
        XCTAssertEqual(nearby.value as? String, "Not selected")
        attachScreenshot(named: "Onboarding 3 - Make Mugshot yours")

        app.buttons["mugshot.onboarding.primary"].tap()
        XCTAssertTrue(app.staticTexts["4 OF 10 · YOUR COFFEE MAP"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Every cafe you rate becomes a pin. Zoom out and watch your whole coffee world come into view."].exists)
        attachScreenshot(named: "Onboarding 4 - Live Map tour")

        app.buttons["mugshot.productTour.next"].tap()
        XCTAssertTrue(app.staticTexts["5 OF 10 · THE FEED"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Your Mix brings the sips most relevant to you forward. Switch to Friends for the intimate view."].exists)
        XCTAssertEqual(app.buttons["mugshot.tab.feed"].value as? String, "Selected")
        attachScreenshot(named: "Onboarding 5 - Live Feed tour")

        app.buttons["mugshot.productTour.next"].tap()
        XCTAssertTrue(app.staticTexts["6 OF 10 · YOUR CAFE LIBRARY"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Favorites, Want to Try, and Lists keep every cafe plan in one place."].exists)
        XCTAssertEqual(app.buttons["mugshot.tab.saved"].value as? String, "Selected")
        attachScreenshot(named: "Onboarding 6 - Live Saved and Lists tour")

        app.buttons["mugshot.productTour.next"].tap()
        XCTAssertTrue(app.staticTexts["7 OF 10 · YOUR JOURNAL"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Every sip, private note, and recipe comes home here."].exists)
        XCTAssertEqual(app.buttons["mugshot.tab.journal"].value as? String, "Selected")
        attachScreenshot(named: "Onboarding 7 - Live Journal tour")

        app.buttons["mugshot.productTour.next"].tap()
        XCTAssertTrue(app.staticTexts["8 OF 10 · A SHORTCUT YOU’LL LOVE"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["In Google Maps, tap Share, choose Mugshot, and save the cafe straight to Want to Try."].exists)
        XCTAssertEqual(app.buttons["mugshot.tab.map"].value as? String, "Selected")
        XCTAssertTrue(app.buttons["mugshot.productTour.startFirstSip"].exists)
        XCTAssertTrue(app.buttons["mugshot.productTour.later"].exists)
        attachScreenshot(named: "Onboarding 8 - Maps share shortcut and first sip choice")

        app.buttons["mugshot.productTour.startFirstSip"].tap()
        let setupGuide = app.descendants(matching: .any)
            .matching(identifier: "mugshot.firstSipGuide.setup").firstMatch
        XCTAssertTrue(setupGuide.waitForExistence(timeout: 3))
        XCTAssertTrue(setupGuide.staticTexts[
            "Mugsy says: Start with the scene. Choose the scene, add the photos you love, then pick the cafe."
        ].firstMatch.exists)
        XCTAssertTrue(app.textFields["logASipV3.drinkName"].exists)
        XCTAssertFalse(app.staticTexts["8 OF 10 · A SHORTCUT YOU’LL LOVE"].exists)
        attachScreenshot(named: "First Sip 1 - Mugsy guided setup")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
