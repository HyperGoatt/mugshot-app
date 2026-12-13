import XCTest

final class MapSearchRecentUITests: XCTestCase {
    private enum Identifier {
        static let addTab = "mugshot.tab.add"
        static let mapTab = "mugshot.tab.map"
        static let drinkName = "logASipV3.drinkName"
        static let cafeSelector = "logASipV3.cafe.selector"
        static let cafeSearchSheet = "logASipV3.cafeSearch.sheet"
        static let cafeSearchRecent =
            "logASipV3.cafeSearch.recent.Mugshot Test Cafe|1 Test Street, Charleston, SC"
        static let seededPhoto = "logASipV3.photos.thumbnail.0"
        static let mapSearchQuery = "map.search.query"
        static let mapSearchCancel = "map.search.cancel"
        static let mapSearchResults = "map.search.results"
        static let mapSearchRecent =
            "map.search.recent.Mugshot Test Cafe|1 Test Street, Charleston, SC"
        static let mapCafeCard = "map.cafeDetail.sheet"
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLogASipRecentSelectsCafeInOneTapWithoutLosingSetup() throws {
        let app = launch(seedPhoto: true)

        element(Identifier.addTab, in: app).tap()
        type("Iced latte", into: Identifier.drinkName, in: app)

        let cafeSelector = element(Identifier.cafeSelector, in: app)
        dismissKeyboardIfNeeded(in: app)
        reveal(cafeSelector, in: app)
        let searchSheet = element(Identifier.cafeSearchSheet, in: app)
        openCafeSearch(from: cafeSelector, sheet: searchSheet, in: app)
        let recent = element(Identifier.cafeSearchRecent, in: app)
        XCTAssertTrue(recent.waitForExistence(timeout: 3))

        recent.tap()

        XCTAssertTrue(cafeSelector.waitForExistence(timeout: 3))
        XCTAssertEqual(cafeSelector.value as? String, "Mugshot Test Cafe")
        XCTAssertTrue(waitForAbsence(of: searchSheet), "One recent tap should dismiss Choose a cafe.")
        XCTAssertEqual(
            (element(Identifier.drinkName, in: app).value as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            "Iced latte"
        )
        XCTAssertTrue(element(Identifier.seededPhoto, in: app).exists)
        attachScreenshot(named: "08 After - One tap composer cafe selection")
    }

    @MainActor
    func testComposerCafeSearchClearAndCancelKeepTheDraft() {
        checkCafeSearch(maximumText: false)
    }

    @MainActor
    func testLargestCafeSearchLeavesRoomToReadAndActOnFailure() {
        checkCafeSearch(maximumText: true)
    }

    @MainActor
    private func checkCafeSearch(maximumText: Bool) {
        let extras = ["--ui-testing-map-search-error", "--ui-testing-reduce-motion"]
            + (maximumText ? ["--ui-testing-accessibility-xxxl"] : [])
        let app = launch(seedPhoto: true, extra: extras)
        let suffix = maximumText ? "-ax" : ""
        element(Identifier.addTab, in: app).tap()
        if !maximumText { type("Pear cortado", into: Identifier.drinkName, in: app) }
        dismissKeyboardIfNeeded(in: app)
        let selector = element(Identifier.cafeSelector, in: app)
        let sheet = element(Identifier.cafeSearchSheet, in: app)
        if maximumText {
            reveal(selector, in: app)
            selector.tap()
            XCTAssertTrue(sheet.waitForExistence(timeout: 4))
        } else {
            openCafeSearch(from: selector, sheet: sheet, in: app)
        }

        let query = app.textFields["logASipV3.cafeSearch.query"]
        XCTAssertTrue(query.waitForExistence(timeout: 4))
        XCTAssertEqual(query.label, "Search places")
        let nearby = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Near me", "Settings", "Find me"]
        )).firstMatch
        XCTAssertTrue(nearby.waitForExistence(timeout: 4))
        let nearSize = nearby.frame.size
        if maximumText { XCTAssertGreaterThan(nearSize.width, 100) }
        let inputArea = searchArea(containing: query, in: app)
        XCTAssertTrue(inputArea.waitForExistence(timeout: 3))
        XCTAssertTrue(inputArea.frame.insetBy(dx: -1, dy: -1).contains(query.frame))
        let queryHeight = inputArea.frame.height
        attachScreenshot(named: "place-picker" + suffix)
        query.tap()
        query.typeText("Maple")
        let clear = app.buttons["Clear cafe search"]
        let retry = app.buttons["Try again"]
        XCTAssertTrue(clear.waitForExistence(timeout: 4))
        XCTAssertTrue(retry.waitForExistence(timeout: 4))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        let clearSize = clear.frame.size
        XCTAssertFalse(inputArea.frame.intersects(clear.frame))
        XCTAssertFalse(query.frame.intersects(clear.frame))
        let space = app.keyboards.firstMatch.frame.minY - inputArea.frame.maxY
        XCTAssertTrue(nearby.isHittable)
        if maximumText {
            XCTAssertLessThanOrEqual(nearby.frame.maxY, app.keyboards.firstMatch.frame.minY - 95)
        }
        attachScreenshot(named: "place-offline" + suffix)
        XCTAssertTrue(clear.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        XCTAssertTrue(app.buttons["Use \"Maple\" as a cafe"].exists)
        XCTAssertEqual(query.value as? String, "Maple")
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 3))
        XCTAssertTrue(retry.waitForNonExistence(timeout: 3))
        XCTAssertTrue(element(Identifier.cafeSearchRecent, in: app).waitForExistence(timeout: 4))
        attachScreenshot(named: "place-cleared" + suffix)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(waitForAbsence(of: sheet))
        XCTAssertEqual(selector.value as? String, "Choose a cafe")
        XCTAssertTrue(element(Identifier.seededPhoto, in: app).exists)
        if !maximumText {
            XCTAssertEqual(element(Identifier.drinkName, in: app).value as? String, "Pear cortado")
        }
        XCTAssertGreaterThanOrEqual(space, 100)
        XCTAssertGreaterThanOrEqual(nearSize.height, 44)
        XCTAssertGreaterThanOrEqual(nearSize.width, 44)
        XCTAssertGreaterThanOrEqual(queryHeight, 44)
        XCTAssertGreaterThanOrEqual(clearSize.height, 44)
        XCTAssertGreaterThanOrEqual(clearSize.width, 44)
    }

    @MainActor
    func testCafeSearchRetryAndTypedPlaceAtLargestTextPreserveThePhoto() {
        let app = launch(seedPhoto: true, extra: [
            "--ui-testing-map-search-error", "--ui-testing-reduce-motion", "--ui-testing-accessibility-xxxl"
        ])
        element(Identifier.addTab, in: app).tap()
        let selector = element(Identifier.cafeSelector, in: app)
        let sheet = element(Identifier.cafeSearchSheet, in: app)
        reveal(selector, in: app)
        selector.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 4))

        let query = app.textFields["logASipV3.cafeSearch.query"]
        XCTAssertTrue(query.waitForExistence(timeout: 4))
        query.tap()
        query.typeText("Maple")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        let retry = app.buttons["Try again"]
        let typed = app.buttons["Use \"Maple\" as a cafe"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        let location = app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Near me", "Settings", "Find me"]
        )).firstMatch
        XCTAssertTrue(location.exists)
        for (action, name) in [(retry, "place-retry-ax"), (typed, "place-manual-ax")] {
            let top = location.frame.maxY
            // On iOS 26 the keyboard frame excludes the suggestion strip.
            // Start each drag inside the scrolling result, above that strip.
            let bottom = min(sheet.frame.maxY, keyboard.frame.minY - 50)
            XCTAssertGreaterThan(bottom - top, 72)
            for _ in 0..<6 {
                if action.isHittable && action.frame.midY < bottom - 12 && action.frame.midY > top + 12 { break }
                let distance = (bottom - top) * 0.68
                let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                    dx: query.frame.midX - app.frame.minX, dy: bottom - 15 - app.frame.minY
                ))
                start.press(forDuration: 0.04, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)))
            }
            attachScreenshot(named: name)
            XCTAssertTrue(action.isHittable, "\(name) at \(action.frame) between \(top) and \(bottom)")
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            XCTAssertLessThan(action.frame.midY, bottom)
            XCTAssertGreaterThan(action.frame.midY, top)
            XCTAssertEqual(query.value as? String, "Maple")
            action.tap()
        }
        XCTAssertTrue(waitForAbsence(of: sheet))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        XCTAssertEqual(selector.value as? String, "Maple")
        XCTAssertTrue(element(Identifier.seededPhoto, in: app).exists)
        attachScreenshot(named: "place-selected-ax")
    }

    @MainActor
    func testBothEdgesFocusTheCafeFieldOnMapAndInTheComposer() {
        let app = launch(seedPhoto: false, extra: ["--ui-testing-reduce-motion"])
        let keyboard = app.keyboards.firstMatch
        element(Identifier.mapTab, in: app).tap()
        for offset: CGFloat in [-21, 21] {
            let query = app.textFields[Identifier.mapSearchQuery]
            XCTAssertTrue(query.waitForExistence(timeout: 5))
            tapEdge(of: query, offset: offset, in: app)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
            app.buttons[Identifier.mapSearchCancel].tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        }

        element(Identifier.addTab, in: app).tap()
        let selector = element(Identifier.cafeSelector, in: app)
        let sheet = element(Identifier.cafeSearchSheet, in: app)
        for offset: CGFloat in [-21, 21] {
            reveal(selector, in: app)
            openCafeSearch(from: selector, sheet: sheet, in: app)
            let query = app.textFields["logASipV3.cafeSearch.query"]
            XCTAssertTrue(query.waitForExistence(timeout: 4))
            tapEdge(of: query, offset: offset, in: app)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
            app.navigationBars.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(waitForAbsence(of: sheet))
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        }
    }

    @MainActor
    private func searchArea(containing field: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        // A previously opened Map can still expose its own search field behind the sheet.
        app.otherElements.matching(identifier: "placeSearch.inputArea")
            .containing(.textField, identifier: field.identifier)
            .firstMatch
    }

    @MainActor
    private func tapEdge(of field: XCUIElement, offset: CGFloat, in app: XCUIApplication) {
        // Use display coordinates so XCTest cannot center the event on the text glyphs.
        let point = field.frame
        let area = searchArea(containing: field, in: app)
        XCTAssertTrue(area.waitForExistence(timeout: 3))
        let hitRegion = area.frame
        XCTAssertGreaterThanOrEqual(hitRegion.height, 44)
        XCTAssertTrue(
            hitRegion.contains(CGPoint(x: point.midX, y: point.midY + offset)),
            "\(field.identifier) \(point), target \(hitRegion), edge \(offset)"
        )
        let origin = app.frame.origin
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: point.midX - origin.x, dy: point.midY - origin.y + offset
        )).tap()
    }

    @MainActor
    func testMapRecentOpensCafeCardInOneTapAndRestoresMapBackground() throws {
        let app = launch(seedPhoto: false)

        element(Identifier.mapTab, in: app).tap()
        let searchField = element(Identifier.mapSearchQuery, in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        searchField.tap()

        searchField.typeText("Mugshot")
        XCTAssertEqual(searchField.value as? String, "Mugshot")
        let clear = app.buttons["Clear search"]
        let cancel = app.buttons[Identifier.mapSearchCancel]
        attachScreenshot(named: "map-typing")
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        XCTAssertGreaterThanOrEqual(searchField.frame.minY, app.statusBars.firstMatch.exists ? app.statusBars.firstMatch.frame.maxY : 20)
        clear.tap()
        attachScreenshot(named: "map-cleared")
        XCTAssertNotEqual(searchField.value as? String, "Mugshot")

        let searchResults = element(Identifier.mapSearchResults, in: app)
        XCTAssertTrue(searchResults.waitForExistence(timeout: 3))
        let recent = element(Identifier.mapSearchRecent, in: app)
        XCTAssertTrue(recent.waitForExistence(timeout: 3))

        recent.tap()

        let cafeCard = element(Identifier.mapCafeCard, in: app)
        XCTAssertTrue(cafeCard.waitForExistence(timeout: 3), "One recent tap should open the cafe card.")
        XCTAssertTrue(app.staticTexts["Mugshot Test Cafe"].exists)
        XCTAssertTrue(
            waitForAbsence(of: searchResults),
            "The search results should leave the background when the cafe card opens."
        )
        XCTAssertTrue(
            waitForAbsence(of: element(Identifier.mapSearchCancel, in: app)),
            "Cancel should leave with the active search interface."
        )
        XCTAssertTrue(
            waitForAbsence(of: searchField),
            "The search field should leave so the cafe card sits over only the map."
        )
        XCTAssertFalse(app.staticTexts["Recent"].exists)
        attachScreenshot(named: "09 After - One tap Map cafe selection")

        let closeCafeCard = app.buttons["Close cafe card"]
        XCTAssertTrue(closeCafeCard.waitForExistence(timeout: 3))
        closeCafeCard.tap()
        XCTAssertTrue(
            element(Identifier.mapSearchQuery, in: app).waitForExistence(timeout: 3),
            "Closing the cafe card should restore Map discovery controls."
        )
    }

    @MainActor
    func testMapShowsTheFirstRecentAtLargestTextWithKeyboardOpen() {
        let app = launch(seedPhoto: false, extra: [
            "--ui-testing-reduce-motion", "--ui-testing-accessibility-xxxl"
        ])
        app.buttons[Identifier.mapTab].tap()
        let search = app.textFields[Identifier.mapSearchQuery]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
        let panel = element(Identifier.mapSearchResults, in: app)
        let recent = element(Identifier.mapSearchRecent, in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: 4))
        XCTAssertTrue(recent.waitForExistence(timeout: 4))
        attachScreenshot(named: "map-recent-ax")

        // A long address can scroll. The first line of the name and the
        // action still need room before the user makes the first gesture.
        let bottom = min(panel.frame.maxY, keyboard.frame.minY - 40)
        XCTAssertGreaterThanOrEqual(bottom - recent.frame.minY, 80)
        XCTAssertTrue(app.buttons["Clear recent searches"].isHittable)
        let origin = app.frame.origin
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: recent.frame.midX - origin.x, dy: recent.frame.minY + 40 - origin.y
        )).tap()
        let card = element(Identifier.mapCafeCard, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Mugshot Test Cafe"].exists)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        attachScreenshot(named: "map-recent-open-ax")
    }

#if targetEnvironment(simulator)
    @MainActor
    func testDecliningLocationKeepsSearchAndSettingsAboveTheMapKey() {
        checkLocationDenial(large: false)
    }

    @MainActor
    func testDecliningLocationAtAccessibilitySizeKeepsTheMapUsable() {
        checkLocationDenial(large: true)
    }

    @MainActor
    private func checkLocationDenial(large: Bool) {
        // Only the isolated Simulator app should ever receive this response.
        // Leave the next location-education test at the initial prompt.
        XCUIApplication().resetAuthorizationStatus(for: .location)
        addTeardownBlock { @MainActor in
            let app = XCUIApplication()
            app.terminate()
            app.resetAuthorizationStatus(for: .location)
        }
        let app = launch(seedPhoto: false, extra: ["--ui-testing-reduce-motion"]
            + (large ? ["--ui-testing-accessibility-xxxl", "--ui-testing-seed-adaptive-map"] : []))
        let suffix = large ? "-ax" : ""
        let map = app.buttons[Identifier.mapTab]
        map.tap()
        let locate = app.buttons["Center on my location"]
        XCTAssertTrue(locate.waitForExistence(timeout: 6))
        locate.tap()
        let request = app.buttons["Use my location"]
        XCTAssertTrue(request.waitForExistence(timeout: 6))
        for _ in 0..<5 where !request.isHittable {
            app.scrollViews.containing(.button, identifier: "Use my location").firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(request.isHittable)
        request.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = system.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow"])
        ).firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 8))
        deny.tap()

        let off = app.staticTexts["Location access is off"]
        let settings = app.buttons["Settings"].firstMatch
        let search = app.textFields[Identifier.mapSearchQuery]
        let key = app.buttons["map.legend.details"]
        XCTAssertTrue(off.waitForExistence(timeout: 6))
        attachScreenshot(named: "deny-off" + suffix)
        XCTAssertTrue(settings.isHittable)
        XCTAssertGreaterThanOrEqual(settings.frame.height + 0.001, 44)
        XCTAssertTrue(search.isHittable)
        XCTAssertTrue(locate.isHittable)
        let legend = key.exists ? key : app.staticTexts["Your ratings"]
        // isHittable returned true with the legend drawn over both buttons.
        XCTAssertLessThan(settings.frame.maxY, legend.frame.minY)
        XCTAssertLessThan(locate.frame.maxY + 24, legend.frame.minY)
        XCTAssertLessThanOrEqual(legend.frame.maxY, map.frame.minY)
        let message = app.staticTexts["Your location is unavailable. Try searching instead."].firstMatch
        XCTAssertFalse(message.exists)
        let initialFrame = locate.frame
        locate.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 2))
        attachScreenshot(named: "deny-locate" + suffix)
        XCTAssertLessThan(message.frame.maxY, legend.frame.minY)
        XCTAssertEqual(locate.frame.midY, initialFrame.midY, accuracy: 1)
        XCTAssertEqual(locate.frame.midX, initialFrame.midX, accuracy: 1)
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        XCTAssertFalse(system.alerts.firstMatch.exists)
        XCTAssertTrue(off.exists)
        if large { XCTAssertTrue(key.exists) }
        if key.exists {
            key.tap()
            XCTAssertTrue(app.staticTexts["Your ratings"].waitForExistence(timeout: 4))
            for item in ["High", "Mid", "Low", "Want to try"] {
                XCTAssertTrue(app.staticTexts[item].exists, item)
            }
            attachScreenshot(named: "deny-key" + suffix)
            tapInsideToolbarEdge(app.buttons["Done"].firstMatch)
            XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
        search.tap()
        let cancel = app.buttons[Identifier.mapSearchCancel]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        attachScreenshot(named: "deny-search" + suffix)
        XCTAssertFalse(off.exists)
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(off.waitForExistence(timeout: 4))
        XCTAssertTrue(settings.isHittable)
        XCTAssertTrue(map.isSelected)
        if large {
            element("map.discovery.scope", in: app).tap()
            let forYou = app.buttons["For You"]
            XCTAssertTrue(forYou.waitForExistence(timeout: 4))
            forYou.tap()
            let card = element("map.forYou.card", in: app)
            let seeAll = element("map.forYou.seeAll", in: app)
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(seeAll.waitForExistence(timeout: 4))
            let issue = app.buttons["map.error.details"]
            let retry = app.buttons["map.error.retry"]
            XCTAssertTrue(issue.waitForExistence(timeout: 6))
            attachScreenshot(named: "deny-recommendation-ax")
            XCTAssertTrue(issue.isHittable)
            XCTAssertTrue(retry.isHittable)
            // Keep the error and its action on one line, including on SE.
            XCTAssertLessThanOrEqual(issue.frame.height, retry.frame.height + 6)
            XCTAssertLessThanOrEqual(settings.frame.maxY, issue.frame.minY)
            XCTAssertLessThanOrEqual(retry.frame.maxY, locate.frame.minY)
            let explanation = issue.value as? String
            XCTAssertFalse(explanation?.isEmpty ?? true)
            issue.tap()
            let alert = app.alerts["Map issue"]
            XCTAssertTrue(alert.waitForExistence(timeout: 4))
            XCTAssertTrue(alert.staticTexts[explanation ?? ""].exists)
            attachScreenshot(named: "deny-explanation-ax")
            alert.buttons["Close"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
            retry.tap()
            XCTAssertTrue(seeAll.isHittable)
            XCTAssertLessThan(locate.frame.maxY, card.frame.minY)
            // At this size the seeded cafe name can take two lines.
            XCTAssertGreaterThanOrEqual(seeAll.frame.minY - card.frame.minY, 130)
            XCTAssertLessThanOrEqual(seeAll.frame.maxY, map.frame.minY)
            seeAll.tap()
            XCTAssertTrue(element("map.forYou.list", in: app).waitForExistence(timeout: 4))
            attachScreenshot(named: "deny-picks-ax")
            tapInsideToolbarEdge(app.buttons["Done"].firstMatch)
            XCTAssertTrue(seeAll.wait(for: \.isHittable, toEqual: true, timeout: 4))
        }
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].isSelected)
    }
#endif

    @MainActor
    func testLocationEducationLeavesSearchAvailable() {
        let app = launch(seedPhoto: false)
        element(Identifier.mapTab, in: app).tap()
        let locate = app.buttons["Center on my location"]
        XCTAssertTrue(locate.waitForExistence(timeout: 6))
        locate.tap()
        let manual = app.buttons["Search manually"]
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        attachScreenshot(named: "location-choice")
        XCTAssertGreaterThanOrEqual(manual.frame.height, 44)
        XCTAssertTrue(manual.isHittable)
        manual.tap()
        let cancel = app.buttons[Identifier.mapSearchCancel]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        attachScreenshot(named: "location-search")
        let results = element(Identifier.mapSearchResults, in: app)
        XCTAssertLessThanOrEqual(results.frame.maxY, app.keyboards.firstMatch.frame.minY - 36)
        cancel.tap()
        XCTAssertTrue(waitForAbsence(of: cancel))
        XCTAssertTrue(locate.isHittable)
    }

    @MainActor
    func testOfflineMapSearchKeepsRetryAndTypedPlaceReachable() {
        continueAfterFailure = true
        let app = launch(seedPhoto: false, extra: ["--ui-testing-map-search-error"])
        element(Identifier.mapTab, in: app).tap()
        let field = element(Identifier.mapSearchQuery, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("Maple")
        let panel = element(Identifier.mapSearchResults, in: app)
        let retry = app.buttons["Try again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        attachScreenshot(named: "map-search-error")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(app.staticTexts["We couldn’t finish that search"].frame.minY, field.frame.maxY)
        for _ in 0..<2 where !retry.isHittable { panel.swipeUp(velocity: .slow) }
        XCTAssertTrue(retry.isHittable)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        let useTyped = app.buttons["Use \"Maple\" as a cafe"]
        for _ in 0..<3 where !useTyped.isHittable { panel.swipeUp(velocity: .slow) }
        XCTAssertTrue(useTyped.isHittable)
        XCTAssertGreaterThanOrEqual(useTyped.frame.height, 44)
        attachScreenshot(named: "map-search-actions")
        XCTAssertEqual(field.value as? String, "Maple")
        app.buttons[Identifier.mapSearchCancel].tap()
        XCTAssertTrue(waitForAbsence(of: panel))
    }

    @MainActor
    private func launch(seedPhoto: Bool, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-seed-map-search-recent"
        ] + extra + (seedPhoto ? ["--ui-testing-seed-photo"] : [])
        // A For You read must fail locally even when built with a linked config.
        app.launchEnvironment["MUGSHOT_SUPABASE_URL"] = "http://127.0.0.1:1"
        app.launchEnvironment["MUGSHOT_SUPABASE_PUBLISHABLE_KEY"] = "fixture-only"
        app.launch()
        XCTAssertTrue(element(Identifier.addTab, in: app).waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func type(_ value: String, into identifier: String, in app: XCUIApplication) {
        let field = element(identifier, in: app)
        reveal(field, in: app)
        field.tap()
        field.typeText(value)
    }

    @MainActor
    private func openCafeSearch(
        from selector: XCUIElement,
        sheet: XCUIElement,
        in app: XCUIApplication
    ) {
        dismissKeyboardIfNeeded(in: app)
        positionAboveComposerFooter(selector, in: app)
        selector.tap()
        if !sheet.waitForExistence(timeout: 1) {
            // XCTest can consume the first synthetic tap solely to end text-field
            // editing. Reposition after the keyboard transition, then retry the
            // same real user action instead of inserting text with Return.
            XCTAssertTrue(
                app.keyboards.firstMatch.waitForNonExistence(timeout: 3),
                "Expected tapping the cafe selector to end drink-name editing."
            )
            positionAboveComposerFooter(selector, in: app)
            selector.tap()
        }
        XCTAssertTrue(sheet.waitForExistence(timeout: 3))
    }

    @MainActor
    private func dismissKeyboardIfNeeded(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return }
        // The composer also contains a horizontal photo strip. Drag the
        // full-height vertical surface so SwiftUI's interactive keyboard
        // dismissal receives the gesture instead of the photo scroller.
        let scrollView = composerScrollView(in: app)
        let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(
            keyboard.waitForNonExistence(timeout: 3),
            "Expected the composer drag to dismiss the drink-name keyboard."
        )
    }

    @MainActor
    private func composerScrollView(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews["logASipV3.scroll"]
    }

    @MainActor
    private func positionAboveComposerFooter(
        _ target: XCUIElement,
        in app: XCUIApplication,
        maximumSwipes: Int = 10
    ) {
        let footer = element("logASipV3.primaryAction", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        XCTAssertTrue(footer.waitForExistence(timeout: 3))

        var swipes = 0
        while swipes < maximumSwipes {
            let targetFrame = target.frame
            let isSafelyVisible = target.isHittable
                && targetFrame.minY >= 112
                && targetFrame.maxY <= footer.frame.minY - 8
            if isSafelyVisible { break }
            if targetFrame.maxY > footer.frame.minY - 8 {
                composerScrollView(in: app).swipeUp()
            } else {
                composerScrollView(in: app).swipeDown()
            }
            swipes += 1
        }
        XCTAssertTrue(
            target.isHittable
                && target.frame.minY >= 112
                && target.frame.maxY <= footer.frame.minY - 8,
            "Expected \(target) to sit above the fixed composer action before tapping."
        )
    }

    @MainActor
    private func reveal(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maximumSwipes: Int = 10
    ) {
        var swipes = 0
        while swipes < maximumSwipes, !element.isHittable {
            composerScrollView(in: app).swipeUp()
            swipes += 1
        }
        XCTAssertTrue(
            element.waitForExistence(timeout: 3) && element.isHittable,
            "Expected \(element) to become visible and tappable."
        )
    }

    @MainActor
    private func waitForAbsence(of element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
