import XCTest

final class SavedCafeRedesignUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testIndependentCafeFiltersAndDraftRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated"]
        app.launch()
        func control(_ id: String) -> XCUIElement { element("saved." + id, in: app) }
        func tap(_ id: String) {
            let button = control(id)
            XCTAssertTrue(button.waitForExistence(timeout: 6), id)
            button.tap()
        }
        let filters = control("filters")
        let apply = control("filters.apply")
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        attachScreenshot(named: "filters-favorites")
        tap("filters")
        tap("filters.option.4.5+")
        XCTAssertEqual(apply.label, "Show 2 cafes")
        tap("filters.option.Not yet visited")
        XCTAssertFalse(apply.isEnabled)
        attachScreenshot(named: "filters-conflict")
        tap("filters.option.Visited")
        XCTAssertTrue(apply.isEnabled)
        attachScreenshot(named: "filters-preview")
        tap("filters.apply")
        XCTAssertTrue(control("filters.remove.4.5+").waitForExistence(timeout: 4))
        attachScreenshot(named: "filters-results")
        tap("category.Want to Try")
        XCTAssertFalse(control("filters.clear").exists)
        tap("filters")
        tap("filters.option.Favorites")
        XCTAssertEqual(apply.label, "Show 1 cafe")
        attachScreenshot(named: "filters-wishlist")
        tap("filters.apply")
        XCTAssertTrue(control("filters.remove.Favorites").waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Juniper & Stone"].exists)
        tap("category.All Cafes")
        tap("filters")
        tap("filters.option.San Francisco")
        tap("filters.cancel")
        XCTAssertFalse(control("filters.remove.San Francisco").exists)
        tap("filters")
        tap("filters.option.San Francisco")
        tap("filters.apply")
        XCTAssertTrue(control("filters.remove.San Francisco").waitForExistence(timeout: 4))
        tap("filters")
        tap("filters.reset")
        tap("filters.cancel")
        XCTAssertTrue(control("filters.remove.San Francisco").waitForExistence(timeout: 4))
        tap("filters.remove.San Francisco")
        XCTAssertTrue(control("filters.remove.San Francisco").waitForNonExistence(timeout: 4))
        tap("category.Favorites")
        XCTAssertTrue(control("filters.remove.4.5+").waitForExistence(timeout: 4))
        tap("filters.clear")
        XCTAssertFalse(control("filters.remove.Visited").exists)
        tap("category.Want to Try")
        XCTAssertTrue(control("filters.remove.Favorites").waitForExistence(timeout: 4))
    }

    @MainActor
    func testSearchKeepsInputAndCanRecoverFromNoMatchesWhileOffline() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=offline-cached"]
        app.launch()
        func control(_ id: String) -> XCUIElement { element("saved." + id, in: app) }
        let filters = control("filters")
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        filters.tap()
        let option = control("filters.option.4.5+")
        XCTAssertTrue(option.waitForExistence(timeout: 6))
        option.tap()
        control("filters.apply").tap()
        let chip = control("filters.remove.4.5+")
        XCTAssertTrue(chip.waitForExistence(timeout: 4))
        let search = app.textFields["saved.search"]
        search.tap()
        search.typeText("Juniper")
        XCTAssertEqual(search.value as? String, "Juniper")
        search.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertEqual(search.value as? String, "Juniper")
        let recover = control("filters.recover")
        XCTAssertTrue(recover.waitForExistence(timeout: 5))
        if !recover.isHittable { app.swipeUp() }
        recover.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "Juniper")
        XCTAssertTrue(app.staticTexts["Juniper & Stone"].waitForExistence(timeout: 4))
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
        let more = app.buttons["More details"]
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertTrue(more.waitForExistence(timeout: 3))
            XCTAssertGreaterThan(app.navigationBars["Cafe details"].frame.minY, app.frame.midY)
            XCTAssertTrue(app.buttons["Favorited"].firstMatch.isHittable)
            more.tap()
            XCTAssertTrue(more.waitForNonExistence(timeout: 4))
            attachScreenshot(named: "map-medium")
        }
        let sheet = element("map.cafeDetail.sheet", in: app)
        sheet.swipeUp()
        XCTAssertTrue(app.staticTexts["Your Mugshot"].waitForExistence(timeout: 5))
        attachScreenshot(named: "map-expanded")
        app.buttons["Close cafe card"].tap()
        XCTAssertTrue(app.textFields["map.search.query"].waitForExistence(timeout: 5))
        attachScreenshot(named: "map-return")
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
        let firstFavorited = app.buttons["saved.cafe.favorite.00000000-0000-4000-8010-000000000101"]
        attachScreenshot(named: "saved-after-filter")
        XCTAssertTrue(firstFavorited.waitForExistence(timeout: 3))
        XCTAssertTrue(firstFavorited.isHittable)
        XCTAssertLessThanOrEqual(firstFavorited.frame.maxY, app.buttons["mugshot.tab.saved"].frame.minY)
        XCTAssertTrue(firstFavorited.isSelected)
        firstFavorited.tap()
        XCTAssertTrue(app.staticTexts["Removed from Favorites"].waitForExistence(timeout: 3))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        attachScreenshot(named: "saved-undo")
        XCTAssertFalse(firstFavorited.isSelected)
        XCTAssertTrue(undo.isHittable)
        XCTAssertGreaterThanOrEqual(undo.frame.height, 44)
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Harborlight Coffee Roasters"].exists)
        attachScreenshot(named: "saved-restored")
        XCTAssertTrue(firstFavorited.waitForExistence(timeout: 3))
        XCTAssertTrue(firstFavorited.isSelected)

        app.terminate()
        app.launchArguments = [
            "--ui-testing",
            "--saved-audit-scenario=populated"
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["Harborlight Coffee Roasters"].waitForExistence(timeout: 5))
        XCTAssertTrue(firstFavorited.waitForExistence(timeout: 3))
        XCTAssertTrue(firstFavorited.isSelected)
    }

    @MainActor
    func testSavingFailureRestoresSpecificCafeAndClearsUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=save-failure"]
        app.launch()
        let label = "Harborlight Coffee Roasters"
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        XCTAssertTrue(card.label.contains("Favorite"))
        let favorite = app.buttons["saved.cafe.favorite.00000000-0000-4000-8010-000000000101"]
        XCTAssertTrue(favorite.isHittable)
        favorite.tap()
        let failure = app.staticTexts["Could not update this cafe. Your confirmed state was restored."]
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        attachScreenshot(named: "saved-reverted")
        XCTAssertTrue(card.label.contains("Favorite"))
        XCTAssertFalse(app.buttons["Undo"].exists)
        XCTAssertTrue(favorite.isEnabled)
        XCTAssertTrue(favorite.isSelected)
        XCTAssertLessThanOrEqual(failure.frame.maxY, app.buttons["mugshot.tab.saved"].frame.minY)
    }

    @MainActor
    func testReplacingUndoReleasesOnlyPreviousRemovedRow() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated"]
        app.launch()
        let cards = app.buttons["Cards"].firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 6))
        cards.tap()
        app.buttons["Compact"].firstMatch.tap()
        // Remove the lower row first. Undo occupies its former hit area on an SE.
        let first = app.buttons["saved.cafe.favorite.00000000-0000-4000-8010-000000000103"]
        let second = app.buttons["saved.cafe.favorite.00000000-0000-4000-8010-000000000101"]
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertTrue(first.isHittable && second.isHittable)
        first.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2))
        XCTAssertFalse(first.isSelected)
        XCTAssertTrue(second.isHittable)
        second.tap()
        XCTAssertFalse(second.isSelected)
        app.buttons["Undo"].tap()
        XCTAssertTrue(second.isSelected)
        XCTAssertTrue(first.waitForNonExistence(timeout: 2))
        attachScreenshot(named: "saved-second-removal")
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launch()
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertTrue(second.isSelected)
        XCTAssertFalse(first.exists)
    }

    @MainActor
    func testCafeSummaryDistinguishesUnknownFromLoadingAndFailure() {
        continueAfterFailure = true
        for scenario in ["detail-loading", "detail-error"] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=\(scenario)"]
            app.launch()
            let cafe = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")).firstMatch
            XCTAssertTrue(cafe.waitForExistence(timeout: 6))
            cafe.tap()
            let detail = element("cafe.detail.sheet", in: app)
            XCTAssertTrue(detail.waitForExistence(timeout: 5))
            detail.swipeUp()
            let header = app.staticTexts["Your Mugshot"]
            for _ in 0..<4 where !header.isHittable { detail.swipeUp(velocity: .slow) }
            XCTAssertTrue(header.isHittable)
            let status = scenario == "detail-loading" ? "Loading your cafe reflection…" : "Cafe relationship could not refresh."
            let message = app.staticTexts[status]
            XCTAssertTrue(message.waitForExistence(timeout: 3))
            if !message.isHittable { detail.swipeUp(velocity: .slow) }
            attachScreenshot(named: "cafe-\(scenario)")
            XCTAssertTrue(message.isHittable)
            XCTAssertFalse(app.staticTexts["Cafe not rated yet"].exists)
            XCTAssertTrue(app.staticTexts["4.8"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testInvitationsAndPublicListControlsAreReadable() {
        continueAfterFailure = true
        for largeText in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-list-controls"]
            if largeText { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
            app.launch()
            let title = "Saturday with the neighborhood book club"
            let join = app.buttons["Join \(title)"]
            XCTAssertTrue(join.waitForExistence(timeout: 6))
            let suffix = largeText ? "-large-type" : ""
            attachScreenshot(named: "list-invitation\(suffix)")
            let consent = app.staticTexts["Jamie Chen invited you to add, remove, and reorder cafes. Cafe details stay hidden until you join."]
            XCTAssertTrue(consent.exists)
            for action in [join, app.buttons["Decline invitation to \(title)"], app.buttons["Try again"],
                           app.buttons["Directions"], app.buttons["Want to Try"]] {
                XCTAssertTrue(action.exists)
                XCTAssertGreaterThanOrEqual(action.frame.height, 44, action.label)
                XCTAssertGreaterThanOrEqual(action.frame.width, 44, action.label)
            }
            let directions = app.buttons["Directions"]
            for _ in 0..<6 where !directions.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(directions.isHittable)
            attachScreenshot(named: "list-cafe\(suffix)")
            app.terminate()
        }
    }

    @MainActor
    func testChoosingAnInvitationRoleLeavesTheFullIdentityVisible() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-list-controls",
            "--ui-testing-list-friends", "--ui-testing-reduce-motion"
        ]
        app.launch()
        let picker = app.navigationBars["Invite a friend"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let view = app.buttons["Can view"].firstMatch
        let edit = app.buttons["Can edit"].firstMatch
        XCTAssertTrue(view.isSelected)
        XCTAssertFalse(edit.isSelected)
        for button in [view, edit] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        }
        let center = edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.withOffset(CGVector(dx: 0, dy: 21)).tap()
        XCTAssertTrue(edit.isSelected)
        XCTAssertFalse(view.isSelected)
        let member = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            "Samira Chamberlain Morales, Saturday coffee group", "@morningvisitors"
        )).firstMatch
        XCTAssertTrue(member.exists)
        attachScreenshot(named: "list-choose-role")
        let role = app.staticTexts["Role"].firstMatch
        let row = app.cells.containing(.staticText, identifier: "Role").firstMatch
        XCTAssertTrue(row.exists)
        // An inset-grouped cell still masks its corners when its background is clear.
        XCTAssertGreaterThanOrEqual(role.frame.minX - row.frame.minX, 12)
        XCTAssertGreaterThanOrEqual(role.frame.minY - row.frame.minY, 5)
        try app.performAccessibilityAudit(for: [.textClipped]) { issue in
            let diagnostic = XCTAttachment(string: issue.element?.debugDescription ?? issue.detailedDescription)
            diagnostic.name = "Invitation clipping"
            diagnostic.lifetime = .keepAlways
            self.add(diagnostic)
            return false
        }
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["morningvisitors · editor"].exists)
        XCTAssertFalse(app.staticTexts["aprilreed · editor"].exists)
    }

    @MainActor
    func testDraggingOverALongNameDoesNotInviteAFriend() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-list-controls",
            "--ui-testing-list-friends", "--ui-testing-accessibility-xxxl",
            "--ui-testing-reduce-motion"
        ]
        app.launch()
        let picker = app.navigationBars["Invite a friend"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let view = app.buttons["Can view"].firstMatch
        let edit = app.buttons["Can edit"].firstMatch
        XCTAssertTrue(view.isSelected)
        XCTAssertGreaterThanOrEqual(edit.frame.height, 44)
        edit.tap()
        XCTAssertTrue(edit.isSelected)
        XCTAssertFalse(view.isSelected)
        attachScreenshot(named: "list-choose-editor")
        try app.performAccessibilityAudit(for: [.textClipped])

        let friend = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Samira Chamberlain")).firstMatch
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.exists)
        let bounds = list.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<8 {
            if friend.exists, friend.isHittable, friend.frame.midY < bounds.maxY - 45 { break }
            let point = origin.withOffset(CGVector(dx: bounds.midX, dy: bounds.maxY - 90))
            point.press(forDuration: 0.08, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -165)))
            XCTAssertTrue(picker.exists)
        }
        XCTAssertTrue(friend.isHittable)
        XCTAssertTrue(friend.label.contains("morningvisitors"))
        // At the end of the list a tall row can contain the whole drag.
        // Finishing inside the row must not count as a tap.
        for _ in 0..<3 {
            let visible = bounds.intersection(friend.frame)
            XCTAssertGreaterThan(visible.height, 175)
            let start = origin.withOffset(CGVector(dx: visible.midX, dy: visible.maxY - 25))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -135)))
            XCTAssertTrue(picker.exists)
            XCTAssertTrue(friend.isEnabled)
        }
        attachScreenshot(named: "list-after-drag")
        try app.performAccessibilityAudit(for: [.textClipped])
        friend.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["morningvisitors · editor"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["aprilreed · editor"].exists)
    }

    @MainActor
    func testPrivateCafeNoteExplainsAndRetainsWantToTry() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated"]
        app.launch()
        let cafe = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")).firstMatch
        XCTAssertTrue(cafe.waitForExistence(timeout: 6))
        XCTAssertFalse(cafe.label.contains("Want to Try"))
        cafe.tap()
        let detail = element("cafe.detail.sheet", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        detail.swipeUp()
        let save = app.buttons["Save note"].firstMatch
        for _ in 0..<5 where !save.isHittable { detail.swipeUp(velocity: .slow) }
        XCTAssertTrue(save.isHittable)
        attachScreenshot(named: "cafe-note-before")
        XCTAssertGreaterThanOrEqual(save.frame.height, 44)
        XCTAssertTrue(app.staticTexts["Only you can see this note. Saving also adds this cafe to Want to Try."].exists)
        let field = element("cafe.note", in: app)
        field.tap()
        field.typeText("Ask for the window seat")
        for _ in 0..<3 where !save.isHittable { detail.swipeUp(velocity: .slow) }
        XCTAssertTrue(save.isHittable)
        save.tap()
        let result = app.staticTexts["Saved privately on this device and added to Want to Try."]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(result.isHittable)
        attachScreenshot(named: "cafe-note-saved")
        let close = app.buttons["Dismiss note status"]
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 3))
        app.buttons["Close cafe card"].tap()
        XCTAssertTrue(cafe.waitForExistence(timeout: 5))
        XCTAssertTrue(cafe.label.contains("Want to Try"))
        cafe.tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 4))
        detail.swipeUp()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "Ask for the window seat")
    }

    @MainActor
    func testLibraryLoadingSeparatesInitialAndCachedContent() {
        for hasCache in [false, true] {
            let app = XCUIApplication()
            let scenario = hasCache ? "loading-cached" : "loading-empty"
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=\(scenario)"]
            app.launch()
            XCTAssertTrue(app.textFields["saved.search"].waitForExistence(timeout: 8))
            attachScreenshot(named: "saved-\(scenario)")
            XCTAssertFalse(app.staticTexts["No favorites yet"].exists)
            XCTAssertFalse(app.buttons["Retry"].exists)
            let initial = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loading saved cafes"))
            let refresh = app.staticTexts["Refreshing your cafe library…"]
            XCTAssertEqual(initial.count, hasCache ? 0 : 1)
            XCTAssertEqual(refresh.exists, hasCache)
            XCTAssertEqual(app.staticTexts["Harborlight Coffee Roasters"].exists, hasCache)
            app.terminate()
        }
    }

    @MainActor
    func testCachedLibraryKeepsPlacesDuringRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=offline-cached"]
        app.launch()
        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 6))
        let existing = app.staticTexts["Harborlight Coffee Roasters"]
        XCTAssertTrue(existing.exists)
        attachScreenshot(named: "saved-offline")
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 3))
        XCTAssertTrue(existing.exists)
        XCTAssertFalse(app.staticTexts["No favorites yet"].exists)
        attachScreenshot(named: "saved-reconnected")
    }

    @MainActor
    func testSearchWithNoMatchesAndCompactRows() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated"]
        app.launch()
        let field = app.textFields["saved.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("qqxqz")
        let empty = app.staticTexts["No cafes match"]
        XCTAssertTrue(empty.waitForExistence(timeout: 4))
        attachScreenshot(named: "saved-no-result")
        XCTAssertTrue(empty.isHittable)
        let clear = app.buttons.matching(identifier: "Clear search")
        XCTAssertEqual(clear.count, 1)
        clear.firstMatch.tap()
        XCTAssertTrue(empty.waitForNonExistence(timeout: 3))
        let style = app.buttons["Cards"].firstMatch
        XCTAssertTrue(style.waitForExistence(timeout: 5))
        style.tap()
        app.buttons["Compact"].firstMatch.tap()
        let row = element("saved.cafe.row.00000000-0000-4000-8010-000000000101", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        attachScreenshot(named: "saved-compact")
        let sort = app.buttons["Sort cafes"].firstMatch
        sort.tap()
        app.buttons["Cafe name"].firstMatch.tap()
        XCTAssertEqual(sort.value as? String, "Cafe name")
        attachScreenshot(named: "saved-sorted")
        sort.tap()
        let recent = app.buttons["Recent activity"].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 4))
        recent.tap()
        XCTAssertTrue(recent.waitForNonExistence(timeout: 4))
        XCTAssertEqual(sort.value as? String, "Recent activity")
        app.buttons["Compact"].firstMatch.tap()
        let cards = app.buttons["Cards"].firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 4))
        cards.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Harborlight Coffee Roasters"].waitForExistence(timeout: 4))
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
        let firstFavorited = app.buttons["saved.cafe.favorite.00000000-0000-4000-8010-000000000101"]
        XCTAssertTrue(firstFavorited.waitForExistence(timeout: 3))
        XCTAssertTrue(firstFavorited.isSelected)
        attachScreenshot(named: "implementation-saved-accessibility-xxxl")

        let harborlightCard = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Harborlight Coffee Roasters")
        ).firstMatch
        XCTAssertTrue(harborlightCard.waitForExistence(timeout: 3))
        harborlightCard.tap()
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
