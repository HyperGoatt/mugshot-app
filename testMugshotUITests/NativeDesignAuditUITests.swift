import XCTest

final class NativeDesignAuditUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    @MainActor
    private func launch(_ args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset"] + args
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    func testLibraryAndJournal() {
        let app = launch(["--saved-audit-scenario=populated"])
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 4))
        capture("journal", in: app)
        app.swipeUp()
        capture("journal-lower", in: app)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["Feed"].waitForExistence(timeout: 4))
        capture("feed", in: app)
        app.swipeUp()
        capture("feed-lower", in: app)
        app.buttons["mugshot.tab.map"].tap()
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        capture("map", in: app)
        app.textFields["Search places"].tap()
        capture("map-search", in: app)
    }

    @MainActor
    func testProfileSettings() {
        let app = launch()
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.buttons["Open your profile"].waitForExistence(timeout: 5))
        capture("journal-empty", in: app)
        app.buttons["Open your profile"].tap()
        let settings = app.buttons["Settings"]
        for _ in 0..<10 where !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.isHittable)
        capture("profile-settings", in: app)
        settings.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 4))
        capture("settings", in: app)
        app.swipeUp()
        capture("settings-lower", in: app)
        app.buttons["Done"].tap()
    }

    @MainActor
    func testCaptureContexts() {
        let app = launch()
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["logASipV3.context.cafe"].waitForExistence(timeout: 4))
        capture("add", in: app)
        app.buttons["logASipV3.context.elsewhere"].tap()
        capture("elsewhere", in: app)
        app.buttons["logASipV3.context.home"].tap()
        XCTAssertTrue(app.staticTexts["Start your Home sip"].waitForExistence(timeout: 4))
        capture("home", in: app)
        app.buttons["logASipV3.home.quickLog"].tap()
        XCTAssertTrue(app.staticTexts["Quick log"].waitForExistence(timeout: 4))
        capture("home-quick", in: app)
    }

    @MainActor
    func testJournalMemoryVariants() {
        for (name, args) in [
            ("photo", [String]()),
            ("without-photo", ["--journal-without-photo"]),
            ("long-text", ["--journal-long-text"]),
            ("missing-file", ["--journal-missing-file"])
        ] {
            let app = launch(["--saved-audit-scenario=populated"] + args)
            app.buttons["mugshot.tab.journal"].tap()
            XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 4))
            let drink = name == "long-text" ? "Iced brown sugar and toasted sesame oat cortado" : "Honey oat cortado"
            XCTAssertTrue(app.staticTexts[drink].firstMatch.waitForExistence(timeout: 4))
            capture("memory-" + name, in: app)
            app.terminate()
        }
    }

    @MainActor
    func testFailedLibraryDoesNotAnnounceAnEmptyCollection() {
        let app = launch(["--saved-audit-scenario=fatal-error"])
        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        capture("saved-failure", in: app)
        XCTAssertFalse(app.staticTexts["No favorites yet"].exists)
        retry.tap()
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 4))
        XCTAssertFalse(retry.exists)
    }

    @MainActor
    func testMissedPhotoIsAnAccessibleAlternative() {
        let app = launch()
        app.buttons["Add"].tap()
        let missed = app.buttons["logASipV3.photoFallback.missed"]
        XCTAssertTrue(missed.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(missed.frame.height, 44)
        missed.tap()
        XCTAssertTrue(missed.isSelected)
        XCTAssertFalse(app.buttons["logASipV3.primaryAction"].isEnabled)
        missed.tap()
        XCTAssertFalse(missed.isSelected)
    }
}
