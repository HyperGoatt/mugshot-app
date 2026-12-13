import XCTest

/// Presentation and local validation only. No submission, provider, or mail actions.
@MainActor
final class MugshotEntryUITests: XCTestCase {
    private func open(_ route: String, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-entry=\(route)"
        ]
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !element.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable)
    }

    private func dismissKeyboard(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            let done = app.buttons["Done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 3))
            done.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        }
    }

    func testEmailActionsAndAccountModeKeepTypedAddress() {
        let app = open("signIn")
        let email = app.textFields.firstMatch
        let signIn = app.buttons["Sign in"].firstMatch
        let forgot = app.buttons["Forgot password?"]
        let resend = app.buttons["Resend confirmation"]
        XCTAssertTrue(email.waitForExistence(timeout: 6))
        capture("entry-sign-in")
        XCTAssertFalse(signIn.isEnabled)
        XCTAssertFalse(forgot.isEnabled)
        XCTAssertFalse(resend.isEnabled)
        reveal(email, in: app)
        focusInsideFieldEdge(email, in: app)
        email.typeText("sample@example.invalid")
        XCTAssertTrue(forgot.isEnabled)
        XCTAssertTrue(resend.isEnabled)
        XCTAssertFalse(signIn.isEnabled)
        capture("entry-email-focused")
        if app.keyboards.firstMatch.exists {
            let done = app.buttons["Done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 3))
            let fieldBottom = email.frame.midY + max(24, email.frame.height / 2)
            XCTAssertLessThanOrEqual(fieldBottom, done.frame.minY + 0.5)
        }
        dismissKeyboard(app)
        let password = app.secureTextFields["Password"].firstMatch
        reveal(password, in: app)
        focusInsideFieldEdge(password, in: app)
        capture("entry-password-focused")
        assertFieldClearsKeyboard(password, in: app, inset: 13)
        dismissKeyboard(app)
        reveal(forgot, in: app)
        capture("entry-email")
        XCTAssertGreaterThanOrEqual(forgot.frame.height, 44)
        XCTAssertGreaterThanOrEqual(resend.frame.height, 44)
        let change = app.buttons["Need an account? Create one"]
        reveal(change, in: app)
        XCTAssertGreaterThanOrEqual(change.frame.height, 44)
        change.tap()
        XCTAssertTrue(app.buttons["Create account"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Use at least eight characters."].exists)
        XCTAssertFalse(resend.exists)
        XCTAssertEqual(email.value as? String, "sample@example.invalid")
        capture("entry-register-email")
        let back = app.buttons["Already have an account? Sign in"]
        reveal(back, in: app)
        back.tap()
        XCTAssertTrue(forgot.waitForExistence(timeout: 3))
        XCTAssertEqual(email.value as? String, "sample@example.invalid")
    }

    func testNextMovesFromEmailToPasswordWithoutSubmitting() {
        let app = open("signIn")
        let email = app.textFields.firstMatch
        let password = app.secureTextFields["Password"].firstMatch
        let signIn = app.buttons["Sign in"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 6))
        reveal(email, in: app)
        focusInsideFieldEdge(email, in: app)
        app.typeText("sample@example.invalid\n")
        XCTAssertFalse(signIn.isEnabled)
        app.typeText("sample-value")
        XCTAssertEqual(email.value as? String, "sample@example.invalid")
        XCTAssertTrue(signIn.isEnabled)
        assertFieldClearsKeyboard(password, in: app, inset: 13)
        dismissKeyboard(app)
    }

    func testNextMovesToConfirmationWithoutChangingPassword() {
        let app = open("password")
        let password = app.secureTextFields["New password"]
        let confirmation = app.secureTextFields["Confirm password"]
        let submit = app.buttons["Update password"]
        XCTAssertTrue(password.waitForExistence(timeout: 6))
        focusInsideFieldEdge(password, in: app)
        app.typeText("sample-value\n")
        XCTAssertFalse(submit.isEnabled)
        app.typeText("sample-value")
        XCTAssertTrue(submit.isEnabled)
        assertFieldClearsKeyboard(confirmation, in: app, inset: 13)
        dismissKeyboard(app)
    }

    func testPasswordMismatchStaysLocalAndLeavesCancellation() {
        let app = open("password")
        let password = app.secureTextFields["New password"]
        let confirmation = app.secureTextFields["Confirm password"]
        let submit = app.buttons["Update password"]
        let cancel = app.buttons["Cancel and sign out"]
        XCTAssertTrue(password.waitForExistence(timeout: 6))
        capture("entry-password")
        XCTAssertFalse(submit.isEnabled)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        focusInsideFieldEdge(password, in: app)
        password.typeText("sample-value")
        dismissKeyboard(app)
        reveal(confirmation, in: app)
        focusInsideFieldEdge(confirmation, in: app)
        confirmation.typeText("other")
        let mismatch = app.staticTexts["passwordRecoveryError"]
        XCTAssertTrue(mismatch.waitForExistence(timeout: 3))
        XCTAssertFalse(submit.isEnabled)
        assertFieldClearsKeyboard(confirmation, in: app, inset: 13)
        dismissKeyboard(app)
        reveal(cancel, in: app)
        XCTAssertTrue(cancel.isEnabled)
        XCTAssertEqual(mismatch.label, "Passwords do not match.")
        capture("entry-password-mismatch")
    }

    func testRequiredProfileKeepsNameAndNormalizesHandleForValidation() {
        let app = open("profile")
        let name = app.textFields["Your name"].firstMatch
        let handle = app.textFields["your_username"]
        let finish = app.buttons["Finish profile"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertTrue(handle.waitForExistence(timeout: 4))
        XCTAssertFalse(finish.isEnabled)
        XCTAssertEqual(name.label, "Display name")
        XCTAssertEqual(handle.label, "Choose your username")
        capture("entry-profile")
        focusInsideFieldEdge(name, in: app)
        name.typeText("Charlie Test")
        assertFieldClearsKeyboard(name, in: app, inset: 13)
        dismissKeyboard(app)
        reveal(handle, in: app)
        handle.tap()
        handle.typeText("ch")
        XCTAssertFalse(finish.isEnabled)
        let invalid = app.staticTexts["Use 3–30 letters, numbers, or underscores."]
        XCTAssertTrue(invalid.waitForExistence(timeout: 3))
        capture("entry-profile-invalid")
        assertFieldClearsKeyboard(handle, in: app, inset: 13)
        handle.typeText("arlie")
        XCTAssertTrue(invalid.waitForNonExistence(timeout: 3))
        XCTAssertTrue(finish.isEnabled)
        XCTAssertTrue(app.staticTexts["Username preview · @charlie"].exists)
        XCTAssertTrue(app.buttons["Choose a profile photo"].exists)
        XCTAssertTrue(app.buttons["Choose a profile banner"].exists)
        XCTAssertEqual(name.value as? String, "Charlie Test")
        dismissKeyboard(app)
        reveal(finish, in: app)
        capture("entry-profile-ready")
    }

    func testGuestAndSetupChoicesStayReachable() {
        for (route, label) in [
            ("guest", "Explore the Map"), ("merge", "Not now"), ("unavailable", "Try again"),
            ("register", "Create account")
        ] {
            let app = open(route)
            let action = app.buttons[label].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 6))
            capture("entry-\(route)")
            reveal(action, in: app)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            if route == "merge" {
                XCTAssertTrue(app.buttons["Merge 7 cafes"].exists)
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(
                    format: "label CONTAINS %@", "guest Home recipes"
                )).firstMatch.exists)
            }
            if route == "unavailable" { XCTAssertGreaterThanOrEqual(app.buttons["Sign out"].frame.height, 44) }
            capture("entry-\(route)-end")
            app.terminate()
        }
    }

    func testAccessibilityTextKeepsEntryAndFallbackActionsInReach() {
        for (route, label) in [
            ("signIn", "Forgot password?"), ("password", "Cancel and sign out"),
            ("profile", "Finish profile"), ("unavailable", "Sign out"), ("merge", "Not now")
        ] {
            let app = open(route, large: true)
            let action = app.buttons[label].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 6))
            capture("entry-\(route)-large-type")
            reveal(action, in: app)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            capture("entry-\(route)-large-actions")
            app.terminate()
        }
    }
}
