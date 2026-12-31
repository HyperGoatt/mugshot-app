import XCTest

final class SavedMapJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSavedSearchSurvivesMapRoundTrip() {
        let app = launchLibrary()
        let all = app.buttons["saved.category.All Cafes"]
        all.tap()
        let search = app.textFields["saved.search"]
        search.tap()
        // Blue Hour is a visited cafe outside both Favorites and Want to Try.
        search.typeText("Blue Hour\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        let result = app.staticTexts["Blue Hour Coffee"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        capture("filtered")

        showMap(app, expecting: "1 cafe")
        let blueHour = element("map.pin.00000000-0000-4000-8010-000000000108", in: app)
        XCTAssertTrue(blueHour.waitForExistence(timeout: 6))
        XCTAssertTrue(blueHour.isHittable)
        capture("filtered-map")

        app.buttons["map.saved.back"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(all.isSelected)
        XCTAssertEqual(search.value as? String, "Blue Hour")
        XCTAssertFalse(app.buttons["saved.cafe.card.00000000-0000-4000-8010-000000000101"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture("back")
    }

    @MainActor
    func testMapOmitsMissingLocationsAndCanClearResults() {
        let app = launchLibrary()
        XCTAssertTrue(app.buttons["saved.category.Favorites"].isSelected)
        capture("saved")

        // Five of six favorites have coordinates. Untitled Corner has none.
        showMap(app, expecting: "5 cafes")
        let favorite = element("map.pin.00000000-0000-4000-8010-000000000101", in: app)
        XCTAssertTrue(favorite.waitForExistence(timeout: 6))
        XCTAssertFalse(element("map.pin.00000000-0000-4000-8010-000000000106", in: app).exists)
        let clear = app.buttons["map.saved.clear"]
        XCTAssertTrue(clear.isHittable)
        let card = app.buttons["map.saved.cafe.00000000-0000-4000-8010-000000000101"]
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        XCTAssertTrue(card.isHittable)
        let locate = app.buttons["Center on my location"]
        XCTAssertTrue(locate.isHittable)
        XCTAssertFalse(locate.frame.intersects(favorite.frame))
        XCTAssertLessThan(favorite.frame.maxY, card.frame.minY)
        capture("map")

        card.tap()
        let detail = element("map.cafeDetail.sheet", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Close cafe card"].waitForExistence(timeout: 4))
        capture("saved-place")
        app.buttons["More details"].tap()
        XCTAssertTrue(element("cafe.note", in: app).waitForExistence(timeout: 5))
        capture("place")
        detail.swipeUp()
        XCTAssertTrue(app.staticTexts["Your Mugshot"].waitForExistence(timeout: 4))
        capture("expanded")
        app.buttons["Favorited"].tap()
        XCTAssertTrue(app.buttons["Favorite"].waitForExistence(timeout: 5))
        app.buttons["Close cafe card"].tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5))
        XCTAssertTrue(clear.isHittable)
        XCTAssertTrue(favorite.waitForNonExistence(timeout: 4))
        XCTAssertFalse(card.exists)
        XCTAssertEqual(app.staticTexts["map.saved.count"].label, "4 cafes")
        clear.tap()
        XCTAssertTrue(app.buttons["map.saved.back"].waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["map.saved.count"].exists)
        XCTAssertTrue(element("map.discovery.scope", in: app).waitForExistence(timeout: 4))
        XCTAssertTrue(element("map.surface", in: app).exists)
        capture("map-cleared")
    }

    @MainActor
    func testClearingSavedMapRestoresForYou() {
        let app = launchLibrary()
        app.buttons["mugshot.tab.map"].tap()
        let pill = app.buttons["map.scope.forYou"]
        XCTAssertTrue(pill.waitForExistence(timeout: 4))
        pill.tap()
        let card = element("map.forYou.card", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(pill.isSelected)
        capture("discover")
        element("map.forYou.seeAll", in: app).tap()
        XCTAssertTrue(element("map.forYou.list", in: app).waitForExistence(timeout: 5))
        capture("picks")
        app.buttons["Done"].tap()
        app.buttons["mugshot.tab.saved"].tap()
        showMap(app, expecting: "5 cafes")
        XCTAssertFalse(card.exists)
        app.buttons["map.saved.clear"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(pill.isSelected)
        XCTAssertFalse(app.buttons["map.saved.back"].exists)
    }

    @MainActor
    private func launchLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--saved-audit-scenario=populated", "--ui-testing-portrait-sips", "--ui-testing-local-map-library"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["saved.showMap"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["saved.cafe.card.00000000-0000-4000-8010-000000000101"].firstMatch.waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func showMap(_ app: XCUIApplication, expecting count: String) {
        let show = app.buttons["saved.showMap"]
        XCTAssertTrue(show.isEnabled)
        XCTAssertEqual(show.value as? String, count)
        show.tap()
        let summary = app.staticTexts["map.saved.count"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label == count || summary.value as? String == count, summary.label)
        XCTAssertTrue(app.buttons["map.saved.back"].isHittable)
        XCTAssertFalse(element("map.cafeDetail.sheet", in: app).exists)
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
