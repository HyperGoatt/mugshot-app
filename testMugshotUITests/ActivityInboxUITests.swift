import XCTest

final class ActivityInboxUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testBellOpensMixedActivityAndReadAllNeverOpensAReminder() {
        let app = launch()
        let logging = app.buttons["activity.row.mugsy:fixture"]
        XCTAssertTrue(logging.waitForExistence(timeout: 15))
        XCTAssertTrue(logging.label.contains("The sequel could be good"))
        XCTAssertTrue(app.buttons["activity.row.activity:00000000-0000-4000-8000-00000000b502"].exists)
        XCTAssertTrue(app.buttons["activity.row.weekly:fixture"].exists)
        capture(app, "01-mixed-activity-inbox")
        app.buttons["Read all"].tap()
        XCTAssertTrue(waitUntilGone(app.buttons["Read all"]))
        XCTAssertFalse(app.staticTexts["activity.preview.destination"].exists)
    }

    @MainActor func testWeeklyReminderOpensItsOriginalWeek() {
        let app = launch()
        let row = app.buttons["activity.row.weekly:fixture"]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); row.tap()
        XCTAssertTrue(app.staticTexts["activity.preview.week"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["activity.preview.week"].label, "2026-11-29T23:00:00Z")
    }

    @MainActor func testUnavailableReminderExplainsAndOffersJournal() {
        let app = launch(extra: ["--activity-inbox-state=unavailable"])
        let row = app.buttons["activity.row.weekly:fixture"]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); row.tap()
        XCTAssertTrue(app.buttons["Open Journal"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["activity.preview.destination"].exists)
        capture(app, "02-unavailable-reminder")
        app.buttons["Open Journal"].tap()
        XCTAssertTrue(app.staticTexts["activity.preview.journal"].waitForExistence(timeout: 10))
    }

    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-activity-inbox"] + extra
        app.launch()
        let bell = app.buttons["Activity"]
        XCTAssertTrue(bell.waitForExistence(timeout: 15)); bell.tap()
        return app
    }
    @MainActor private func waitUntilGone(_ item: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: item)], timeout: 10) == .completed
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
