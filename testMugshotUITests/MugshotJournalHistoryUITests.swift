import XCTest

/// Signed-out Simulator journeys. The archive uses fixture projections, so
/// filter changes here never call bookmark, profile or sharing services.
@MainActor
final class MugshotJournalHistoryUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func open(large: Bool = false, history: Bool = true, bookmarkStates: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion"]
        if history { app.launchArguments.append("--ui-testing-journal-history") }
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        if bookmarkStates { app.launchArguments.append("--journal-bookmark-states") }
        app.launch()
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(journal.waitForExistence(timeout: 10))
        journal.tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        return app
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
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
        for _ in 0..<18 {
            if element.exists && element.isHittable {
                // A partly visible Journal shortcut may be behind the floating dock.
                let dock = app.buttons["mugshot.tab.journal"].firstMatch
                if !dock.exists || element.frame.midY < dock.frame.minY - 16 { return }
            }
            if element.exists && element.frame.midY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(element.isHittable)
    }

    private func archive(_ app: XCUIApplication) {
        let entry = app.buttons["Archive"].firstMatch
        reveal(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Your Journal"].waitForExistence(timeout: 7))
        XCTAssertFalse(app.staticTexts["Recent sips"].exists)
    }

    func testJournalSearchMatchesPrivateNoteWithoutShowingItsText() {
        let app = open()
        app.buttons["Search sips"].tap()
        let search = app.textFields["journal.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("bookshelf orange")
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'journal.sip.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(cards.count, 1)
        XCTAssertTrue(cards.firstMatch.label.contains("Orange blossom cortado"))
        XCTAssertFalse(cards.firstMatch.label.contains("bookshelf"))
        XCTAssertFalse(app.staticTexts["Window seat by the bookshelf"].exists)
        app.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No matching sips"].waitForExistence(timeout: 4))
        XCTAssertEqual(cards.count, 0)
        app.buttons["All"].firstMatch.tap()
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 4))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["All"].firstMatch.isSelected)
    }

    func testHistoryHasAMemoryAndASeparateBookmarkAction() {
        let app = open()
        capture("journal-owner", app)
        let archiveButton = app.buttons["Archive"].firstMatch
        reveal(archiveButton, in: app)
        capture("on-this-sip", app)
        XCTAssertTrue(app.buttons["Reflections"].firstMatch.exists)
        archive(app)
        let coffee = app.buttons["Ferry blend"].firstMatch
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        capture("archive", app)
        let height = coffee.frame.height
        let bookmarks = app.buttons["Show bookmarked entries"].firstMatch
        bookmarks.tap()
        let showAll = app.buttons["Show all journal entries"].firstMatch
        XCTAssertTrue(showAll.waitForExistence(timeout: 4))
        capture("archive-bookmarked", app)
        XCTAssertTrue(app.staticTexts["Hand brew"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Orange blossom cortado"].firstMatch.exists)
        showAll.tap()
        reveal(coffee, in: app)
        coffee.tap()
        XCTAssertTrue(coffee.isSelected)
        capture("archive-coffee", app)
        app.buttons["Cafe"].firstMatch.tap()
        XCTAssertFalse(coffee.exists)
        app.buttons["All"].firstMatch.tap()
        XCTAssertTrue(app.buttons["All coffee"].firstMatch.isSelected)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(archiveButton.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testAnniversaryReturnsToJournalWhenTheSipCannotLoad() {
        let app = open()
        let anniversary = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "On This Sip", "Cardamom latte"
        )).firstMatch
        reveal(anniversary, in: app)
        anniversary.tap()
        let close = app.buttons["Back"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        let retry = app.buttons["Try again"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        capture("anniversary-offline", app)
        close.tap()
        XCTAssertTrue(anniversary.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].firstMatch.isSelected)
        capture("anniversary-return", app)
    }

    func testTimelineCalendarAndMapKeepTheSameFilter() {
        let app = open()
        archive(app)
        let cafe = app.buttons["Cafe"].firstMatch
        XCTAssertTrue(cafe.waitForExistence(timeout: 5))
        cafe.tap()
        XCTAssertTrue(cafe.isSelected)
        let calendar = app.buttons["Calendar"].firstMatch
        let timeline = app.buttons["Timeline"].firstMatch
        let map = app.buttons.matching(NSPredicate(
            format: "label == 'Map' AND identifier != 'mugshot.tab.map'"
        )).firstMatch
        let height = calendar.frame.height
        calendar.tap()
        XCTAssertTrue(calendar.isSelected)
        capture("archive-calendar", app)
        map.tap()
        XCTAssertTrue(map.isSelected)
        XCTAssertTrue(app.staticTexts["4 located cafe sips"].firstMatch.waitForExistence(timeout: 5))
        capture("archive-map", app)
        timeline.tap()
        XCTAssertTrue(timeline.isSelected)
        XCTAssertTrue(cafe.isSelected)
        capture("archive-timeline", app)
        let memory = app.buttons["Open Orange blossom cortado"].firstMatch
        reveal(memory, in: app)
        let bookmark = app.buttons["Bookmark sip"].firstMatch
        reveal(bookmark, in: app)
        capture("archive-row", app)
        XCTAssertGreaterThanOrEqual(bookmark.frame.height + 0.001, 44)
        XCTAssertLessThanOrEqual(bookmark.frame.maxX, memory.frame.minX)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testSearchCanFindPrivateNoteWithoutShowingItInResults() {
        let app = open()
        archive(app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        if !field.isHittable { app.swipeDown() }
        field.tap()
        app.typeText("bookshelf")
        XCTAssertTrue(app.staticTexts["Orange blossom cortado"].firstMatch.waitForExistence(timeout: 5))
        capture("archive-search", app)
        XCTAssertFalse(app.staticTexts["Hand brew"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Window seat by the bookshelf"].exists)
        app.typeText("zzz")
        capture("archive-no-match", app)
        XCTAssertFalse(app.staticTexts["Orange blossom cortado"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Your journal starts with a sip"].exists)
        let empty = app.staticTexts["No matching sips"].firstMatch
        reveal(empty, in: app)
        capture("archive-no-match-detail", app)
        let clear = app.buttons["Clear search"].firstMatch
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        XCTAssertTrue(app.staticTexts["Orange blossom cortado"].firstMatch.waitForExistence(timeout: 6))
    }

    func testPendingAndFailedBookmarkRowsKeepTheirPriorState() {
        let app = open(bookmarkStates: true)
        archive(app)
        let pending = app.buttons["Updating bookmark"].firstMatch
        reveal(pending, in: app)
        XCTAssertFalse(pending.isEnabled)
        XCTAssertFalse(pending.isSelected)
        capture("archive-pending", app)
        let error = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Couldn’t update this bookmark"
        )).firstMatch
        reveal(error, in: app)
        let failed = app.buttons["Remove bookmark"].firstMatch
        XCTAssertTrue(failed.isSelected)
        XCTAssertTrue(failed.isEnabled)
        capture("archive-error", app)
    }

    func testArchiveAtAccessibilitySize() {
        let app = open(large: true)
        archive(app)
        let calendar = app.buttons["Calendar"].firstMatch
        reveal(calendar, in: app)
        capture("archive-large", app)
        calendar.tap()
        XCTAssertTrue(calendar.isSelected)
        capture("archive-calendar-large", app)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].isSelected)
    }

    func testAccountArchiveWithNoHistoryCanClose() {
        let app = open(history: false)
        archive(app)
        capture("archive-empty", app)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].isSelected)
    }

    func testReflectionOpensWithoutSharing() {
        checkReflection(large: false)
    }

    func testReflectionAtAccessibilitySize() {
        checkReflection(large: true)
    }

    private func checkReflection(large: Bool) {
        let app = open(large: large)
        let button = app.buttons["Reflections"].firstMatch
        reveal(button, in: app)
        button.tap()
        let suffix = large ? "-large" : ""
        XCTAssertTrue(app.navigationBars["Monthly reflection"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mugshot.tab.journal"].firstMatch.exists)
        capture("reflection" + suffix, app)
        let audience = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Private sips can shape these details"
        )).firstMatch
        reveal(audience, in: app)
        capture("reflection-audience" + suffix, app)
        let share = app.buttons["Share this reflection"].firstMatch
        reveal(share, in: app)
        XCTAssertTrue(share.isEnabled)
        XCTAssertLessThanOrEqual(audience.frame.maxY, share.frame.minY + 1)
        XCTAssertGreaterThanOrEqual(share.frame.height + 0.001, 44)
        capture("reflection-share" + suffix, app)
        let facts = app.staticTexts["Your coffee story"].firstMatch
        reveal(facts, in: app)
        capture("reflection-facts" + suffix, app)
        app.swipeUp()
        capture("reflection-end" + suffix, app)
        XCTAssertFalse(app.staticTexts["Window seat by the bookshelf"].exists)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].firstMatch.isSelected)
    }

    func testReflectionArtworkUsesOnlyTheSummary() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-people-recap-design-qa",
            "--ui-testing-reflection-artwork"
        ]
        app.launch()
        XCTAssertTrue(app.images["Reflection artwork"].firstMatch.waitForExistence(timeout: 10))
        capture("reflection-artwork", app)
    }

    func testYearlyReflectionPreviewAndPrivatePeopleAtLargeText() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-people-recap-design-qa",
            "--ui-testing-reflection-year", "--ui-testing-accessibility-xxxl"
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Yearly reflection"].waitForExistence(timeout: 8))
        capture("reflection-year", app)
        let person = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "16 sips with Amanda"
        )).firstMatch
        reveal(person, in: app)
        app.swipeUp(velocity: .slow)
        capture("reflection-year-people", app)
        XCTAssertTrue(person.exists)
    }

    func testReflectionPeopleStayInJournal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-people-recap-design-qa"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Monthly reflection"].waitForExistence(timeout: 8))
        let people = app.descendants(matching: .any)["journal.reflection.people"].firstMatch
        reveal(people, in: app)
        app.swipeUp()
        capture("reflection-people", app)
        XCTAssertTrue(people.exists)
    }
}
