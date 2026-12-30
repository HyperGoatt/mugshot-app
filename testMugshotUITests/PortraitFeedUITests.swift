import XCTest

@MainActor
final class PortraitFeedUITests: XCTestCase {
    func testPortraitPostFitsAboveGlassAndCaptionOpensDetail() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--saved-audit-scenario=populated", "--ui-testing-portrait-sips"
        ]
        app.launch()
        let feed = app.buttons["mugshot.tab.feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 12))
        feed.tap()

        func button(_ prefix: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        let post = button("Open Orange iced latte at ")
        XCTAssertTrue(post.waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Photo unavailable"].firstMatch.exists)
        XCTAssertEqual(post.frame.width, app.frame.width, accuracy: 1)
        let caption = button("Missed the water taxi.")
        XCTAssertTrue(caption.isHittable)
        let like = button("Like,")
        let comment = button("Comment,")
        let unsave = button("Unsave cafe")
        for action in [like, comment, unsave] {
            XCTAssertTrue(action.isHittable)
            XCTAssertGreaterThanOrEqual(action.frame.minY, caption.frame.maxY - 1)
            XCTAssertLessThanOrEqual(action.frame.maxY, feed.frame.minY)
        }
        like.tap()
        XCTAssertTrue(button("Unlike,").waitForExistence(timeout: 3))
        unsave.tap()
        XCTAssertTrue(button("Save cafe").waitForExistence(timeout: 3))
        let fullCaption = caption.label
        XCTAssertTrue(fullCaption.contains("orange peel twist."))
        caption.tap()
        XCTAssertTrue(app.buttons["Back"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[fullCaption].firstMatch.waitForExistence(timeout: 4))
    }

    func testFriendDetailKeepsActionsWhileReadingSharedNotes() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-sip-detail-design-qa", "--ui-testing-sip-detail-friend",
            "--ui-testing-sip-detail-photo-design-qa", "--preview-crop=portrait"
        ]
        app.launch()
        let screen = app.scrollViews["sip.detail.screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 6))
        let like = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like sip,'")).firstMatch
        let comment = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Comment,'")).firstMatch
        let save = app.buttons["Save cafe"]
        let actions = [like, comment, save]
        for action in actions { XCTAssertTrue(action.isHittable) }
        let y = like.frame.midY
        let journal = app.buttons["sip.detail.journal.toggle"]
        for _ in 0..<4 where !journal.isHittable { screen.swipeUp(velocity: .slow) }
        XCTAssertTrue(journal.isHittable)
        XCTAssertEqual(journal.label, "Maya’s journal, Friends")
        XCTAssertEqual(journal.value as? String, "Expanded")
        XCTAssertFalse(app.buttons["Edit sip"].exists)
        for action in actions { XCTAssertTrue(action.isHittable) }
        XCTAssertEqual(like.frame.midY, y, accuracy: 1)
    }
}
