import XCTest

/// Hardware acceptance is read-only: migrating a mixed legacy group must not
/// broaden the owner's consent merely to exercise an automated toggle.
final class MugsyLiveBackendAcceptanceUITests: XCTestCase {
    @MainActor
    func testOwnerHasTwoInlineNotificationChoices() throws {
#if targetEnvironment(simulator)
        throw XCTSkip("This read-only acceptance check requires explicitly authorized hardware.")
#endif
        guard ProcessInfo.processInfo.environment["MUGSHOT_LIVE_OWNER_ACCEPTANCE"] == "1" else {
            throw XCTSkip("Live owner acceptance requires explicit per-run authorization.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--debug-open-notification-settings"]
        app.launch()
        let reminders = app.switches["notifications.reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 40))
        XCTAssertTrue(app.switches["notifications.friendActivity"].exists)
        XCTAssertFalse(app.buttons["mugsy.settings.save"].exists)
        XCTAssertFalse(app.buttons["mugsy.settings.pause7"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Two notification choices in Settings"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
