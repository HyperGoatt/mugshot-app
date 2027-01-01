import XCTest

final class CafeDetailsUITests: XCTestCase {
    @MainActor
    func testUndiscoveredCafeKeepsActionsAndHidesMissingRatings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated"]
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Juniper & Stone")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        for _ in 0..<3 where !card.isHittable { app.swipeUp() }
        card.tap()
        let detail = app.descendants(matching: .any)["cafe.detail.sheet"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        detail.swipeUp()
        XCTAssertTrue(app.buttons["Directions"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Log a Sip"].firstMatch.isHittable)
        let save = app.buttons["cafe.detail.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 3) && save.isHittable)
        XCTAssertEqual(save.label, "Saved")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mugshot cafe score")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Looking up cafe details…"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["cafe.detail.hours"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Cafe not rated yet"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Cafe with no visits"
        capture.lifetime = .keepAlways
        add(capture)
        save.tap()
        let remove = app.buttons["Remove from Want to Try"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        remove.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        XCTAssertEqual(save.label, "Save")
        app.buttons["Close cafe card"].tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5))
    }
}
