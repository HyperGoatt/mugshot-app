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
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 4))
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
        let passport = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Who can see it"))
        XCTAssertEqual(passport.count, 0)
        let height = retry.frame.height
        retry.tap()
        XCTAssertTrue(signIn.exists)
        XCTAssertEqual(passport.count, 0)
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
        let visit = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Pour another one"
        )).firstMatch
        reveal(visit, in: app)
        XCTAssertTrue(visit.label.contains("public sip"))
        let sharing = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "New posts start with Friends"
        )).firstMatch
        reveal(sharing, in: app)
        XCTAssertTrue(sharing.label.contains("Everyone"))
        capture("settings-home", in: app)
        let rawNotes = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "The Raw note audience"
        )).firstMatch
        XCTAssertTrue(rawNotes.waitForExistence(timeout: 3))
        reveal(rawNotes, in: app)
        XCTAssertTrue(rawNotes.label.contains("sip and place notes"))
        XCTAssertTrue(rawNotes.label.contains("Private"))
        for _ in 0..<3 where rawNotes.frame.maxY > app.frame.maxY - 40 {
            app.swipeUp(velocity: .slow)
        }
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
        reveal(password, in: app)
        // Settings has its own Done in the background behind this sheet.
        let dismissKeyboard = app.buttons["mugshot.keyboard.done"].firstMatch
        XCTAssertFalse(dismissKeyboard.exists)
        focusInsideFieldEdge(password, in: app)
        capture("settings-verification-keyboard", in: app)
        assertFieldClearsKeyboard(password, in: app, inset: 13)
        XCTAssertFalse(app.buttons["Verify and Delete Account"].isEnabled)
        dismissKeyboard.tap()
        XCTAssertTrue(dismissKeyboard.waitForNonExistence(timeout: 4))
        XCTAssertTrue(password.exists)
        app.swipeUp(velocity: .slow)
        capture("settings-verification-end", in: app)
        tapInsideToolbarEdge(app.buttons["Cancel"])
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
        if large {
            let decision = app.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ AND label CONTAINS %@", "Action", "Content hidden"
            )).firstMatch
            XCTAssertTrue(decision.exists)
            let subject = app.staticTexts["Applies to"].firstMatch
            let value = app.staticTexts["Comment"].firstMatch
            XCTAssertTrue(subject.exists)
            XCTAssertTrue(value.exists)
            XCTAssertLessThanOrEqual(subject.frame.maxY, value.frame.minY)
            let statement = app.descendants(matching: .any).matching(NSPredicate(
                format: "label == %@", "Appeal statement"
            )).firstMatch
            reveal(statement, in: app)
            statement.tap()
            app.typeText("Review")
            XCTAssertFalse(submit.isEnabled)
            app.typeText(" my comment")
            XCTAssertTrue(submit.isEnabled)
            capture("safety-appeal-typing", in: app)
            assertFieldClearsKeyboard(statement, in: app)
            if app.keyboards.firstMatch.exists {
                let done = app.buttons["Done"].firstMatch
                XCTAssertTrue(done.waitForExistence(timeout: 5))
                done.tap()
            }
            XCTAssertTrue((statement.value as? String)?.contains("Review my comment") == true)
        }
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
        assertFieldClearsKeyboard(details, in: app)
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
        assertFieldClearsKeyboard(text, in: app)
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

    func testDefaultCafeAudienceIsReadableAtLargestText() throws {
        let app = open(large: true)
        show("Audience Defaults", in: app)
        let audience = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Default audience"
        )).firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 5))
        capture("default-before-choosing", in: app)
        // A native value truncated to “P…e” still had a complete accessibility
        // label. Check the rendering as well as the announced selection.
        try app.performAccessibilityAudit(for: [.textClipped])
        let options = ["Private", "Friends", "Everyone"]
        let original = try XCTUnwrap(options.first {
            audience.label.contains($0) || (audience.value as? String) == $0
        })
        for name in options.filter({ $0 != original }) + [original] {
            audience.tap()
            let choice = app.buttons[name].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            let selected = NSPredicate(format: "value == %@ OR label ENDSWITH %@", name, name)
            let reflected = XCTNSPredicateExpectation(predicate: selected, object: audience)
            XCTAssertEqual(XCTWaiter.wait(for: [reflected], timeout: 4), .completed)
            XCTAssertGreaterThanOrEqual(audience.frame.height + 0.001, 44)
            capture("default-" + name.lowercased(), in: app)
            try app.performAccessibilityAudit(for: [.textClipped])
        }
        let profile = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Sign in to check"
        )).firstMatch
        reveal(profile, in: app)
        for _ in 0..<4 where profile.frame.maxY > app.frame.maxY {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(profile.isHittable)
        capture("default-profile-unavailable", in: app)
        XCTAssertFalse(app.switches["Show Friends Mugshots"].exists)
        back(in: app)
    }

    func testMapAndAppearanceValuesAtLargestText() throws {
        let app = open(large: true)
        show("Map and Location", in: app)
        let distance = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Distance units"
        )).firstMatch
        XCTAssertTrue(distance.waitForExistence(timeout: 5))
        capture("settings-location-large", in: app)
        try app.performAccessibilityAudit(for: [.textClipped])
        distance.tap()
        XCTAssertTrue(app.buttons["Kilometers"].firstMatch.waitForExistence(timeout: 4))
        capture("settings-distance-menu", in: app)
        // Close the menu by choosing its existing value.
        let choice = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ OR label IN %@", "Automatic", ["Miles", "Kilometers"]
        )).allElementsBoundByIndex.first { $0.isSelected }
        try XCTUnwrap(choice).tap()
        XCTAssertTrue(app.buttons["Kilometers"].firstMatch.waitForNonExistence(timeout: 4))
        back(in: app)
        show("Display and Accessibility", in: app)
        capture("settings-appearance-large", in: app)
        try app.performAccessibilityAudit(for: [.textClipped])
        reveal(app.switches["Rating haptics"].firstMatch, in: app)
        capture("settings-text-size", in: app)
        back(in: app)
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
