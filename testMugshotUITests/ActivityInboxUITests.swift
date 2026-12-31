import XCTest

final class ActivityInboxUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testSharedPostsShowReceivedAndSentFromActivity() {
        let app = launch(extra: ["--activity-inbox-state=empty"])
        let shared = app.buttons["activity.shared"]
        XCTAssertTrue(shared.waitForExistence(timeout: 10))
        shared.tap()
        let received = app.buttons["shared.post.Received"]
        XCTAssertTrue(received.waitForExistence(timeout: 8))
        XCTAssertTrue(received.label.contains("From @jules"))
        XCTAssertTrue(received.label.contains("By @maya"))
        app.buttons["Sent"].tap()
        let sent = app.buttons["shared.post.Sent"]
        XCTAssertTrue(sent.waitForExistence(timeout: 8))
        XCTAssertTrue(sent.label.contains("To @luis"))
        XCTAssertFalse(received.exists)
        sent.tap()
        let destination = app.staticTexts["shared.preview.destination"]
        XCTAssertTrue(destination.waitForExistence(timeout: 8))
        XCTAssertEqual(destination.label, "00000000-0000-4000-8000-00000000F065")
    }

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
        XCTAssertTrue(logging.label.hasPrefix("Read."))
        XCTAssertFalse(app.staticTexts["activity.preview.destination"].exists)
        capture(app, "activity-read")
    }

    @MainActor func testInitialFailureCanRetryWithoutAcknowledgingTheInbox() {
        let app = launch(extra: ["--activity-inbox-state=offline"])
        let retry = app.buttons["Try Again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Read all"].exists)
        capture(app, "activity-failure")
        let height = retry.frame.height
        retry.tap()
        let first = app.buttons["activity.row.mugsy:fixture"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.hasPrefix("Unread"))
        XCTAssertFalse(retry.exists)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    @MainActor func testEmptyInboxKeepsBothDestinations() {
        let app = launch(extra: ["--activity-inbox-state=empty"])
        XCTAssertTrue(app.buttons["Log a Sip"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Explore Map"].exists)
        XCTAssertFalse(app.buttons["Read all"].exists)
        capture(app, "activity-empty")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(app.buttons["Explore Map"]))
    }

    @MainActor func testTagAndListTargetsAreDistinctFromTheMessage() {
        let app = launch(extra: ["--activity-inbox-state=actions"])
        let remove = app.buttons["Remove tag"]
        let list = app.buttons["Review cafe list"]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        XCTAssertTrue(list.exists)
        capture(app, "activity-actions")
        for button in [remove, list] {
            XCTAssertGreaterThanOrEqual(button.frame.height + 0.001, 44)
        }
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

    @MainActor func testActivityAtAccessibilitySizeCanReadWithoutOpening() {
        let app = launch(extra: ["--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"])
        let first = app.buttons["activity.row.mugsy:fixture"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.hasPrefix("Unread"))
        capture(app, "activity-large-top")
        XCTAssertGreaterThan(first.frame.height, 110)
        let week = app.buttons["activity.row.weekly:fixture"]
        for _ in 0..<6 where !week.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(week.isHittable)
        capture(app, "activity-large-bottom")
        app.buttons["Read all"].tap()
        XCTAssertTrue(waitUntilGone(app.buttons["Read all"]))
        XCTAssertFalse(app.staticTexts["activity.preview.destination"].exists)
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
