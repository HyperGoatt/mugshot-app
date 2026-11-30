import XCTest

/// Local shell acceptance only. The parent runner verifies inert backend and
/// analytics configuration; these cases never authenticate or seed a service.
final class ReleaseSupplementalUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testElsewherePrivateSaveSurvivesRelaunchWithoutASettingScore() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.add"].waitForExistence(timeout: 6))
        app.buttons["mugshot.tab.add"].tap()

        let elsewhere = element("logASipV3.context.elsewhere", in: app)
        tapVisible(elsewhere, in: app)
        XCTAssertTrue(elsewhere.isSelected)
        XCTAssertFalse(element("logASipV3.primaryAction", in: app).isEnabled)

        tapVisible(element("logASipV3.photoFallback.missed", in: app), in: app)
        let drink = "Release train matcha"
        replaceText(drink, in: element("logASipV3.drinkName", in: app), app: app)
        dismissKeyboard(in: app)
        replaceText("Train window", in: element("logASipV3.locationName", in: app), app: app)
        dismissKeyboard(in: app)
        tapPrimary(in: app)
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 5))

        // Elsewhere needs a sip score; its setting score remains optional.
        XCTAssertFalse(element("logASipV3.primaryAction", in: app).isEnabled)
        tapVisible(element("logASipV3.sipScore", in: app), in: app)
        tapPrimary(in: app)
        XCTAssertTrue(app.staticTexts["How was the setting?"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("logASipV3.primaryAction", in: app).isEnabled)
        tapPrimary(in: app)
        XCTAssertTrue(app.staticTexts["Publish Mugshot"].waitForExistence(timeout: 5))

        let privateAudience = element("logASipV3.visibility.audience.private", in: app)
        replaceText("A quiet train-window memory.", in: element("logASipV3.caption", in: app), app: app)
        dismissKeyboard(in: app)
        revealVisible(privateAudience, in: app)
        XCTAssertTrue(privateAudience.waitForExistence(timeout: 3))
        XCTAssertTrue(privateAudience.isSelected, "Elsewhere must start Private without audience promotion.")
        tapPrimary(in: app)
        XCTAssertTrue(element("logASipV3.shareHub", in: app).waitForExistence(timeout: 6))
        capture("Elsewhere private save")

        app.terminate()
        app.launchArguments = ["--ui-testing", "--ui-testing-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].waitForExistence(timeout: 6))
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertEqual(app.buttons["mugshot.tab.journal"].value as? String, "Selected")
        XCTAssertTrue(app.staticTexts[drink].firstMatch.waitForExistence(timeout: 6),
            "The same private Elsewhere memory must remain in Journal after process termination.")
        capture("Elsewhere Journal after relaunch")
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func tapPrimary(in app: XCUIApplication) {
        let button = element("logASipV3.primaryAction", in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        XCTAssertTrue(button.isEnabled)
        tapVisible(button, in: app)
    }

    @MainActor
    private func tapVisible(_ target: XCUIElement, in app: XCUIApplication) {
        revealVisible(target, in: app)
        target.tap()
    }

    @MainActor
    private func revealVisible(_ target: XCUIElement, in app: XCUIApplication) {
        let footer = element("logASipV3.primaryAction", in: app)
        for _ in 0..<12 {
            let covered = target.exists && footer.exists
                && target.identifier != footer.identifier && target.frame.maxY > footer.frame.minY - 8
            if target.exists && target.isHittable && !covered { return }
            if target.exists && target.frame.minY < 115 { app.swipeDown() }
            else { app.swipeUp() }
        }
        XCTFail("Expected the requested control to be reachable above the composer footer: \(target.identifier)")
    }

    @MainActor
    private func replaceText(_ text: String, in field: XCUIElement, app: XCUIApplication) {
        tapVisible(field, in: app)
        let length = (field.value as? String)?.count ?? 0
        if length > 0 { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length)) }
        for character in text { field.typeText(String(character)) }
        XCTAssertEqual(field.value as? String, text, "The complete authored text must reach the field before saving.")
    }

    @MainActor
    private func dismissKeyboard(in app: XCUIApplication) {
        // A connected hardware keyboard can leave an accessory-bar proxy in
        // the tree without an onscreen keyboard obscuring the next field.
        guard app.keyboards.firstMatch.exists else { return }
        let done = app.buttons.matching(NSPredicate(format: "label == %@", "Done"))
        XCTAssertTrue(done.firstMatch.waitForExistence(timeout: 3))
        guard let reachable = done.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            XCTFail("Keyboard Done must be reachable before continuing.")
            return
        }
        reachable.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
