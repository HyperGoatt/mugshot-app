import XCTest

final class MugsyReminderUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testTwoInlineTogglesSaveIndependentlyWithoutAdvancedControls() {
        let app = launch()
        let reminders = app.switches["notifications.reminders"]
        let friends = app.switches["notifications.friendActivity"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 15))
        XCTAssertTrue(friends.exists)
        XCTAssertEqual(reminders.value as? String, "0")
        XCTAssertEqual(friends.value as? String, "0")
        XCTAssertFalse(app.buttons["mugsy.settings.save"].exists)
        XCTAssertFalse(app.buttons["mugsy.settings.pause7"].exists)
        XCTAssertFalse(app.staticTexts["Preferred time"].exists)
        XCTAssertFalse(app.staticTexts["Pace"].exists)
        capture(app, "10-two-notification-toggles")
        for choice in [reminders, friends] {
            XCTAssertGreaterThanOrEqual(choice.frame.height, 44)
        }
        tapSwitch(reminders)
        expectSwitch(reminders, value: "1")
        XCTAssertEqual(friends.value as? String, "0")
        tapSwitch(friends)
        expectSwitch(friends, value: "1")
        // The label is also a target. It must produce one change and leave
        // the other group untouched, even on a wide iPad.
        reminders.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.4)).tap()
        expectSwitch(reminders, value: "0")
        XCTAssertEqual(friends.value as? String, "1")
        capture(app, "11-independent-friend-activity")
    }

    @MainActor func testFailedToggleShowsConfirmedChoiceAndRetries() {
        let app = launch(state: "save-failure")
        let reminders = app.switches["notifications.reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 15))
        tapSwitch(reminders)
        let retry = app.buttons["notifications.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertEqual(reminders.value as? String, "0")
        capture(app, "12-notification-toggle-retry")
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        retry.tap()
        expectSwitch(reminders, value: "1")
        XCTAssertEqual(app.switches["notifications.friendActivity"].value as? String, "0")
    }

    @MainActor func testUnavailableBackendKeepsBothChoicesDisabled() {
        let app = launch(state: "unavailable")
        let reminders = app.switches["notifications.reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 15))
        XCTAssertFalse(reminders.isEnabled)
        XCTAssertFalse(app.switches["notifications.friendActivity"].isEnabled)
        XCTAssertTrue(app.buttons["notifications.retry"].exists)
        XCTAssertTrue(app.staticTexts["Current choices unavailable"].exists)
        XCTAssertEqual(reminders.value as? String, "Unavailable")
        capture(app, "notifications-unavailable")
    }

    @MainActor func testLargeTextKeepsBothChoicesReachable() {
        let app = launch(extra: ["--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"])
        let reminders = app.switches["notifications.reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 15))
        scrollTo(reminders, in: app)
        XCTAssertTrue(reminders.isHittable)
        capture(app, "notifications-large-reminders")
        let friends = app.switches["notifications.friendActivity"]
        for _ in 0..<7 where friends.frame.midY > app.frame.maxY - 80 {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(friends.isHittable)
        XCTAssertLessThan(friends.frame.midY, app.frame.maxY)
        capture(app, "13-notifications-large-text")
    }

    @MainActor private func tapSwitch(_ element: XCUIElement) {
        // SwiftUI exposes a row-wide accessibility switch around the native
        // UISwitch. Tap the trailing control, as a finger does, not its label.
        let native = element.switches.firstMatch
        if native.exists {
            native.tap()
        } else {
            element.tap()
        }
    }

    @MainActor private func expectSwitch(_ element: XCUIElement, value: String) {
        let match = NSPredicate(format: "value == %@ AND enabled == true", value)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: element)], timeout: 10), .completed)
    }

    @MainActor func testJournalReminderFlowsWithContentAndLeavesHeadersClear() {
        // Exercise the production tab shell and Journal, rather than the
        // isolated preferences preview, so a global overlay regression fails.
        let app = XCUIApplication()
        // Include real local entries so the Journal exceeds the iPad viewport.
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-mugsy-journal-card",
            "--saved-audit-scenario=populated", "--journal-long-text"
        ]
        app.launch()
        let feed = app.buttons["mugshot.tab.feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 15))
        feed.tap()
        let feedHeader = app.staticTexts["mugshot.screen.title.feed"]
        XCTAssertTrue(feedHeader.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(feedHeader.frame.height, 0)
        XCTAssertTrue(app.frame.contains(feedHeader.frame), "The Feed title must remain inside the visible screen.")
        XCTAssertTrue(app.buttons["Search feed"].isHittable, "The Feed header’s real action must remain usable.")
        let card = app.descendants(matching: .any).matching(identifier: "mugsy.journal.card").firstMatch
        XCTAssertFalse(card.exists, "Journal reminders must never cover the Feed header.")
        capture(app, "07-feed-header-clear")

        app.buttons["mugshot.tab.journal"].tap()
        let journalHeader = app.staticTexts["mugshot.screen.title.journal"]
        XCTAssertTrue(journalHeader.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(journalHeader.frame.height, 0)
        XCTAssertTrue(app.frame.contains(journalHeader.frame), "The Journal title must be visible at the top.")
        let journalScroll = app.scrollViews.firstMatch
        XCTAssertTrue(journalScroll.exists)
        let open = app.buttons["mugsy.card.open"]
        let dock = app.buttons["mugshot.tab.journal"]
        var scrolled = false
        for _ in 0..<5 where !open.isHittable || open.frame.maxY > dock.frame.minY {
            scrolled = true
            journalScroll.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(open.isHittable)
        XCTAssertLessThanOrEqual(open.frame.maxY, dock.frame.minY)
        XCTAssertGreaterThanOrEqual(open.frame.height + 0.001, 44)
        if journalHeader.exists {
            XCTAssertLessThanOrEqual(journalHeader.frame.maxY, card.frame.minY + 2,
                "The reminder belongs below the Journal header in normal document flow.")
        }
        let originalCardY = card.frame.minY
        capture(app, "08-journal-reminder-inline")
        if scrolled { journalScroll.swipeDown() } else { journalScroll.swipeUp() }
        XCTAssertTrue(!card.exists || abs(card.frame.minY - originalCardY) > 8,
            "The reminder must scroll with Journal content instead of covering the header.")
        capture(app, "09-journal-reminder-scrolled")

        feed.tap()
        XCTAssertTrue(feedHeader.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.contains(feedHeader.frame))
        XCTAssertTrue(app.buttons["Search feed"].isHittable)
        XCTAssertFalse(card.exists, "Switching away from Journal must not leave its reminder over another tab.")
    }

    @MainActor private func launch(state: String = "settings", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-mugsy-reminders", "--mugsy-reminders-state=\(state)"] + extra
        app.launch()
        return app
    }

    @MainActor private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<9 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
