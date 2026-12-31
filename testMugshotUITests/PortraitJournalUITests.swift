import XCTest

@MainActor
final class PortraitJournalUITests: XCTestCase {
    private let sip = "00000000-0000-4000-8010-000000000201"

    func testSeeAllOpensCalendarAndBackKeepsSelectedDay() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
                               "--saved-audit-scenario=populated", "--ui-testing-portrait-sips"]
        app.launch()
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(journal.waitForExistence(timeout: 12))
        journal.tap()
        let all = app.buttons["See all"]
        XCTAssertTrue(all.waitForExistence(timeout: 6))
        let first = app.buttons["journal.sip." + sip].firstMatch
        XCTAssertTrue(first.exists)
        all.tap()
        let day = app.buttons["journal.day." + sip]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()
        XCTAssertTrue(app.buttons["Show month"].exists)
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        first.tap()
        let back = app.buttons["Back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Your sip"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Share sip"].exists)
        XCTAssertTrue(app.buttons["Sip actions"].exists)
        let screen = app.scrollViews["sip.detail.screen"]
        let cafe = app.buttons["sip.detail.jump.cafe"]
        XCTAssertTrue(cafe.waitForExistence(timeout: 3))
        for _ in 0..<3 where !cafe.isHittable { screen.swipeUp(velocity: .slow) }
        cafe.tap()
        let notes = app.buttons["sip.detail.journal.toggle"]
        let sipNote = app.staticTexts["Orange peel on the rim. Ask for the half pump."]
        let cafeNote = app.staticTexts["The window table overlooks the canal."]
        XCTAssertTrue(sipNote.waitForExistence(timeout: 3))
        XCTAssertTrue(cafeNote.exists)
        XCTAssertFalse(app.buttons["sip.detail.taste.toggle"].exists)
        XCTAssertTrue(app.buttons["Edit sip"].exists)
        XCTAssertTrue(notes.waitForExistence(timeout: 4))
        XCTAssertEqual(notes.label, "Your journal, Only you")
        XCTAssertEqual(notes.value as? String, "Expanded")
        notes.tap()
        XCTAssertTrue(sipNote.waitForNonExistence(timeout: 2))
        XCTAssertFalse(cafeNote.exists)
        XCTAssertEqual(notes.value as? String, "Collapsed")
        notes.tap()
        XCTAssertTrue(cafeNote.waitForExistence(timeout: 2))
        XCTAssertEqual(notes.value as? String, "Expanded")
        back.tap()
        XCTAssertTrue(app.buttons["Show month"].waitForExistence(timeout: 4))
        app.buttons["Show month"].tap()
        app.buttons["Show list"].tap()
        XCTAssertFalse(app.buttons["Show list"].exists)
        XCTAssertTrue(first.waitForExistence(timeout: 3))
    }
}
