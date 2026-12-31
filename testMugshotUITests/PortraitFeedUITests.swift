import XCTest

@MainActor
final class PortraitFeedUITests: XCTestCase {
    private func capture(_ name: String, in app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testFriendsTitleSwitchesScopeAndKeepsSearchAvailable() {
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
        let menu = app.buttons["mugshot.screen.title.feed"]
        XCTAssertTrue(menu.waitForExistence(timeout: 4))
        XCTAssertEqual(menu.label, "Friends")
        for title in ["Your Mix", "Everyone", "Friends"] {
            menu.tap()
            let option = app.buttons[title].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 3))
            option.tap()
            XCTAssertTrue(menu.wait(for: \.label, toEqual: title, timeout: 3))
        }
        XCTAssertTrue(app.buttons["Search feed"].isHittable)
        XCTAssertTrue(app.buttons["Activity"].isHittable)
    }

    func testOneLineCaptionStaysCloseToActionsAndReactionPreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--saved-audit-scenario=populated", "--ui-testing-portrait-sips", "--ui-testing-short-caption"
        ]
        app.launch()
        let feed = app.buttons["mugshot.tab.feed"]
        XCTAssertTrue(feed.waitForExistence(timeout: 12))
        feed.tap()
        let caption = app.buttons["feed.caption"].firstMatch
        let like = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Like,'")).firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 6))
        XCTAssertTrue(like.waitForExistence(timeout: 4))
        if !like.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertGreaterThanOrEqual(like.frame.minY, caption.frame.maxY - 1)
        XCTAssertLessThanOrEqual(like.frame.minY - caption.frame.minY, 34)
        like.tap()
        let people = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Liked by you'")).firstMatch
        XCTAssertTrue(people.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(people.frame.minY - caption.frame.minY, 40)
        let unlike = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unlike,'")).firstMatch
        XCTAssertLessThanOrEqual(unlike.frame.maxY, feed.frame.minY)
        capture("Short caption and reaction", in: app)
        caption.tap()
        XCTAssertTrue(app.buttons["Back"].firstMatch.waitForExistence(timeout: 5))
    }

    func testPortraitPostShowsBothRatingsAndCaptionOpensDetail() {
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
        capture("Friends", in: app)
        XCTAssertFalse(app.staticTexts["Photo unavailable"].firstMatch.exists)
        XCTAssertEqual(post.frame.width, app.frame.width - 36, accuracy: 2)
        XCTAssertTrue(app.buttons["feed.rating.sip"].firstMatch.exists)
        XCTAssertTrue(app.buttons["feed.rating.cafe"].firstMatch.exists)
        let caption = button("Missed the water taxi.")
        XCTAssertTrue(caption.isHittable)
        if !button("Unsave cafe").isHittable { app.swipeUp(velocity: .slow) }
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
        if !caption.isHittable { app.swipeDown(velocity: .slow) }
        let fullCaption = caption.label
        XCTAssertTrue(fullCaption.contains("orange peel twist."))
        caption.tap()
        XCTAssertTrue(app.buttons["Back"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[fullCaption].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Orange peel on the rim. Ask for the half pump."].exists)
        XCTAssertFalse(app.staticTexts["The window table overlooks the canal."].exists)
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isHittable)
        capture("Detail", in: app)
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
        XCTAssertTrue(app.staticTexts["Luis’s sip"].firstMatch.waitForExistence(timeout: 4))
        let portrait = app.descendants(matching: .any)["sip.detail.photo.0"].firstMatch
        XCTAssertTrue(portrait.waitForExistence(timeout: 4))
        XCTAssertEqual(portrait.frame.width * 4 / 3, portrait.frame.height, accuracy: 2)
        let sip = app.buttons["sip.detail.jump.sip"]
        let cafe = app.buttons["sip.detail.jump.cafe"]
        XCTAssertTrue(sip.waitForExistence(timeout: 4))
        capture("Luis", in: app)
        XCTAssertTrue(sip.label.contains("4.9"))
        XCTAssertTrue(cafe.label.contains("4.7"))
        for _ in 0..<3 where !sip.isHittable { screen.swipeUp(velocity: .slow) }
        sip.tap()
        let journal = app.buttons["sip.detail.journal.toggle"]
        XCTAssertTrue(journal.waitForExistence(timeout: 4))
        XCTAssertEqual(journal.label, "Luis’s journal, Public")
        XCTAssertEqual(journal.value as? String, "Expanded")
        let milk = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Milk integration'")).firstMatch
        XCTAssertTrue(milk.waitForExistence(timeout: 4))
        XCTAssertTrue((milk.value as? String)?.contains("More importance") == true)
        let sipNote = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Silky right'")).firstMatch
        let cafeNote = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'We got our old'")).firstMatch
        capture("Journal", in: app)
        XCTAssertTrue(sipNote.exists)
        XCTAssertTrue(cafeNote.exists)
        XCTAssertFalse(app.buttons["sip.detail.taste.toggle"].exists)
        XCTAssertFalse(app.buttons["Edit sip"].exists)
        journal.tap()
        XCTAssertTrue(sipNote.waitForNonExistence(timeout: 2))
        capture("Collapsed", in: app)
        XCTAssertFalse(cafeNote.exists)
        XCTAssertEqual(journal.value as? String, "Collapsed")
        XCTAssertTrue(app.staticTexts["Same time next week?"].exists)
        journal.tap()
        XCTAssertTrue(cafeNote.waitForExistence(timeout: 2))
        XCTAssertEqual(journal.value as? String, "Expanded")
        XCTAssertFalse(app.sheets.firstMatch.exists)
    }
}
