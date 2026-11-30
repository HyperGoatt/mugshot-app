import XCTest

final class SavedCafeRedesignUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSavedDetailAndMapHandoff() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--saved-audit-scenario=populated"
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Harborlight Coffee Roasters"].waitForExistence(timeout: 4))
        attachScreenshot(named: "implementation-saved-favorites")

        let harborlightCard = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")
        ).firstMatch
        XCTAssertTrue(harborlightCard.waitForExistence(timeout: 3))
        harborlightCard.tap()

        let detail = element("cafe.detail.sheet", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Log a Sip"].waitForExistence(timeout: 3))
        attachScreenshot(named: "implementation-detail-medium")

        detail.swipeUp()
        XCTAssertTrue(app.staticTexts["Your Mugshot"].waitForExistence(timeout: 3))
        attachScreenshot(named: "implementation-detail-expanded")

        let close = app.buttons["Close cafe card"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()

        let moreActions = app.buttons["More actions for Harborlight Coffee Roasters"]
        XCTAssertTrue(moreActions.waitForExistence(timeout: 3))
        moreActions.tap()
        let showOnMap = app.buttons["Show on Map"]
        XCTAssertTrue(showOnMap.waitForExistence(timeout: 3))
        showOnMap.tap()

        XCTAssertTrue(element("map.surface", in: app).waitForExistence(timeout: 6))
        XCTAssertTrue(element("map.cafeDetail.sheet", in: app).waitForExistence(timeout: 5))
        attachScreenshot(named: "implementation-map-compact-detail")
    }

    @MainActor
    func testSavedSearchCategoriesAndUndo() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--saved-audit-scenario=populated"
        ]
        app.launch()

        let wantToTry = element("saved.category.Want to Try", in: app)
        XCTAssertTrue(wantToTry.waitForExistence(timeout: 6))
        wantToTry.tap()
        XCTAssertTrue(app.staticTexts["Juniper & Stone"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Paper Moon Espresso"].exists)

        let search = app.textFields["saved.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("Cedar")
        XCTAssertTrue(app.staticTexts["Cedar Room"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Juniper & Stone"].exists)
        app.buttons["Clear search"].tap()

        let favorites = element("saved.category.Favorites", in: app)
        favorites.tap()
        // Scope the mutation to one known cafe, and finish search editing before
        // using the bottom Undo bar. An existing element can still be covered
        // by the keyboard and cannot establish that an Undo tap was delivered.
        search.tap()
        search.typeText("Harborlight\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3),
            "Submitting Saved search must leave the cafe actions and Undo reachable.")
        let harborlight = app.buttons["saved.cafe.card.00000000-0000-4000-8010-000000000101"]
        XCTAssertTrue(harborlight.waitForExistence(timeout: 3))
        XCTAssertTrue(harborlight.label.contains("Harborlight Coffee Roasters"))
        XCTAssertTrue(harborlight.label.contains(", Favorite"))
        let favorited = app.buttons.matching(NSPredicate(format: "label == %@", "Favorited"))
        XCTAssertEqual(favorited.count, 1, "The search must isolate Harborlight before changing its state.")
        XCTAssertTrue(favorited.firstMatch.isHittable)
        favorited.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Removed from Favorites"].waitForExistence(timeout: 3))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(undo.isHittable, "Undo must be reachable before attempting the action.")
        undo.tap()
        let restoredFavorite = NSPredicate(format: "label CONTAINS %@", ", Favorite")
        XCTAssertTrue(harborlight.waitForExistence(timeout: 3))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: restoredFavorite, object: harborlight
        )], timeout: 3), .completed, "Undo must restore Harborlight itself.")

        app.terminate()
        app.launchArguments = [
            "--ui-testing",
            "--saved-audit-scenario=populated"
        ]
        app.launch()
        XCTAssertTrue(harborlight.waitForExistence(timeout: 5))
        XCTAssertTrue(harborlight.label.contains(", Favorite"),
            "Harborlight's restored favorite state must survive relaunch.")
    }

    @MainActor
    func testAccessibilityXXXLReflowsSavedAndDetail() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--saved-audit-scenario=populated",
            "--ui-testing-accessibility-xxxl"
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Log a Sip"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Favorited"].firstMatch.waitForExistence(timeout: 3))
        attachScreenshot(named: "implementation-saved-accessibility-xxxl")

        let harborlightCard = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")
        ).firstMatch
        XCTAssertTrue(harborlightCard.waitForExistence(timeout: 3))
        tapCardPhotoAboveTabBar(harborlightCard, in: app)
        XCTAssertTrue(element("cafe.detail.sheet", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Favorite"].exists || app.buttons["Favorited"].exists)
        attachScreenshot(named: "implementation-detail-accessibility-xxxl")
    }

    @MainActor
    func testSipCafeLinkReturnsToTheCafeDetail() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--saved-audit-scenario=populated"
        ]
        app.launch()

        let harborlightCard = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")
        ).firstMatch
        XCTAssertTrue(harborlightCard.waitForExistence(timeout: 6))
        harborlightCard.tap()

        let cafeDetail = element("cafe.detail.sheet", in: app)
        XCTAssertTrue(cafeDetail.waitForExistence(timeout: 4))
        cafeDetail.swipeUp()

        let sip = app.staticTexts["Honey oat cortado"]
        for _ in 0..<5 where !sip.isHittable {
            cafeDetail.swipeUp()
        }
        XCTAssertTrue(sip.waitForExistence(timeout: 3) && sip.isHittable)
        sip.tap()

        let sipDetail = element("sip.detail.screen", in: app)
        XCTAssertTrue(sipDetail.waitForExistence(timeout: 4))
        let cafeLink = element("sip.detail.cafe", in: app)
        XCTAssertTrue(cafeLink.waitForExistence(timeout: 3))
        cafeLink.tap()

        XCTAssertTrue(cafeDetail.waitForExistence(timeout: 4))
        XCTAssertFalse(sipDetail.exists)
        XCTAssertTrue(app.staticTexts["Harborlight Coffee Roasters"].exists)
    }

    @MainActor
    private func tapCardPhotoAboveTabBar(_ card: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews["saved.cafeLibrary.scroll"].firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 3))
        let tabs = ["map", "feed", "add", "saved", "journal"].map {
            app.buttons["mugshot.tab.\($0)"]
        }
        for _ in 0..<8 {
            let barTop = tabs.filter(\.exists).map { $0.frame.minY }.min() ?? app.frame.maxY
            let photoPoint = CGPoint(x: card.frame.minX + 36, y: card.frame.minY + 36)
            if card.exists && card.isHittable,
               photoPoint.y > scroll.frame.minY + 24,
               photoPoint.y < barTop - 16 {
                card.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: 36, dy: 36)).tap()
                return
            }
            if card.exists && photoPoint.y <= scroll.frame.minY + 24 { scroll.swipeDown() }
            else { scroll.swipeUp() }
        }
        XCTFail("The cafe photo must be visible above the floating tab bar before opening details.")
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
