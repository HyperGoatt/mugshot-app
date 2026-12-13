import XCTest

/// The real Settings stack with a local notification coordinator and no signed-in user.
/// Exercise navigation, disclosure and cancellation. Never export or confirm deletion.
@MainActor
final class MugshotSettingsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func open(large: Bool = false, verification: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-mugsy-reminders",
            "--ui-testing-reduce-motion"
        ]
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        if verification { app.launchArguments.append("--mugsy-reminders-state=verification") }
        app.launch()
        XCTAssertTrue(app.buttons[verification ? "Cancel" : "Done"].waitForExistence(timeout: 10))
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            if element.exists && element.frame.midY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(element.isHittable)
    }

    private func show(_ label: String, in app: XCUIApplication) {
        let button = app.buttons[label].firstMatch
        reveal(button, in: app)
        XCTAssertGreaterThanOrEqual(button.frame.height + 0.001, 44)
        button.tap()
    }

    private func back(in app: XCUIApplication) {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4))
    }

    func testPassportRetryDoesNotShowAnUnverifiedAudience() {
        let app = open()
        show("Audience Defaults", in: app)
        let signIn = app.staticTexts["Sign in to manage your Taste Passport audience."].firstMatch
        reveal(signIn, in: app)
        let retry = app.buttons["Try again"].firstMatch
        reveal(retry, in: app)
        capture("passport-settings", in: app)
        XCTAssertFalse(app.buttons["Who can see it"].exists)
        let height = retry.frame.height
        retry.tap()
        XCTAssertTrue(signIn.exists)
        XCTAssertFalse(app.buttons["Who can see it"].exists)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testVisibilityAndPreferenceDestinations() {
        let app = open()
        show("Audience Defaults", in: app)
        let unknown = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Sign in to check"
        )).firstMatch
        XCTAssertTrue(unknown.waitForExistence(timeout: 4))
        XCTAssertFalse(app.switches["Show Friends Mugshots"].exists)
        let history = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "including older ones"
        )).firstMatch
        reveal(history, in: app)
        capture("settings-visibility", in: app)
        app.swipeUp()
        capture("settings-notes", in: app)
        back(in: app)
        show("Friend Discovery", in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Mugshot couldn’t load your discovery settings"
        )).firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["People suggestions"].exists)
        capture("settings-discovery-error", in: app)
        back(in: app)
        show("Coffee Preferences", in: app)
        let save = app.buttons["Save preferences"]
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        let tea = app.buttons["Tea"]
        let habit = app.buttons["Mostly Home"]
        XCTAssertTrue(tea.waitForExistence(timeout: 3))
        tea.tap()
        XCTAssertTrue(tea.isSelected)
        reveal(habit, in: app)
        habit.tap()
        XCTAssertTrue(habit.isSelected)
        habit.tap()
        XCTAssertFalse(habit.isSelected)
        capture("settings-preferences", in: app)
        reveal(save, in: app)
        capture("settings-preferences-end", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4))
    }

    func testAccountDisclosureAndCancel() {
        let app = open()
        show("Data and Cloud Health", in: app)
        let signOut = app.buttons["Sign Out"]
        XCTAssertTrue(app.buttons["Prepare Mugshot export"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["No pending work on this device"].exists)
        capture("settings-account", in: app)
        reveal(signOut, in: app)
        XCTAssertGreaterThanOrEqual(signOut.frame.height + 0.001, 44)
        show("Delete Account", in: app)
        let alert = app.alerts["Delete your account?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        XCTAssertTrue(alert.buttons["Verify and Delete"].exists)
        capture("settings-warning", in: app)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(signOut.exists)
        back(in: app)
    }

    func testVerificationOnlyOffersApplicableChoicesAndCancels() {
        let app = open(verification: true)
        let password = app.secureTextFields["accountDeletionPassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Verify and Delete Account"].isEnabled)
        XCTAssertTrue(app.buttons["Verify with Google"].exists)
        capture("settings-verification", in: app)
        app.swipeUp(velocity: .slow)
        capture("settings-verification-end", in: app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(password.waitForNonExistence(timeout: 4))
    }

    private func safetyForms(large: Bool) {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-mugsy-reminders",
            "--mugsy-reminders-state=safety", "--ui-testing-reduce-motion"
        ]
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        let review = app.buttons["Review"]
        XCTAssertTrue(review.waitForExistence(timeout: 6))
        let suffix = large ? "-large" : ""
        capture("safety-banner" + suffix, in: app)
        let retry = app.buttons["Try again"].firstMatch
        XCTAssertGreaterThanOrEqual(retry.frame.height + 0.001, 44)
        let height = review.frame.height
        review.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        let submit = app.buttons["Submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 4))
        XCTAssertFalse(submit.isEnabled)
        capture("safety-appeal" + suffix, in: app)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))

        show("Report a comment", in: app)
        XCTAssertTrue(submit.waitForExistence(timeout: 4))
        XCTAssertFalse(submit.isEnabled)
        let details = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Report details")
        ).firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 4))
        details.tap()
        app.typeText("Duplicate comment")
        XCTAssertTrue(submit.isEnabled)
        capture("safety-report" + suffix, in: app)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))

        show("Edit my comment", in: app)
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        XCTAssertFalse(save.isEnabled)
        let text = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Comment text")
        ).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 4))
        text.tap()
        app.typeText(" with cinnamon")
        XCTAssertTrue(save.isEnabled)
        capture("safety-comment" + suffix, in: app)
        if app.keyboards.firstMatch.exists {
            let done = app.buttons["Done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 4))
            done.tap()
        }
        let error = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Your edit couldn’t be saved"
        )).firstMatch
        XCTAssertTrue(error.exists)
        XCTAssertTrue((text.value as? String)?.contains("cinnamon") == true)
        capture("safety-comment-feedback" + suffix, in: app)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testSafetyFormsPreserveDraftsUntilCancellation() {
        safetyForms(large: false)
    }

    func testSafetyFormsAtAccessibilitySize() {
        safetyForms(large: true)
    }

    func testSafetyAccessBoundaries() {
        let app = open()
        for (label, name) in [
            ("Shared Content Status", "screening"), ("Safety and Account Status", "safety"),
            ("Blocked Accounts", "blocked")
        ] {
            show(label, in: app)
            XCTAssertFalse(app.buttons["Approve sharing"].exists)
            XCTAssertFalse(app.buttons["Unblock"].exists)
            capture("settings-\(name)", in: app)
            back(in: app)
        }
    }

    func testLocationDisplayAndHelp() {
        let app = open()
        for (label, name) in [
            ("Map and Location", "location"), ("Display and Accessibility", "appearance"),
            ("About Mugshot", "about"), ("Privacy", "privacy"), ("Terms", "terms"),
            ("Support and Feedback", "support")
        ] {
            show(label, in: app)
            XCTAssertFalse(app.alerts.firstMatch.exists)
            capture("settings-\(name)", in: app)
            back(in: app)
        }
    }

    func testLargeTextPreservesPrivacyAndAccountActions() {
        let app = open(large: true)
        let defaults = app.buttons["Audience Defaults"]
        reveal(defaults, in: app)
        capture("settings-large-type", in: app)
        defaults.tap()
        capture("settings-visibility-large", in: app)
        back(in: app)
        show("Account and Sign In", in: app)
        reveal(app.buttons["Delete Account"], in: app)
        capture("settings-account-large", in: app)
        back(in: app)
    }
}
