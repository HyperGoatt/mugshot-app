import XCTest

/// Synthetic people and profiles. Do not change a relationship, open Contacts or send a message.
@MainActor
final class MugshotCommunityUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func open(_ route: String, large: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-\(route)-design-qa"
        ]
        app.launchArguments += extra
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func reveal(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<14 {
            if item.exists && item.isHittable { return }
            if item.exists && item.frame.maxY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(item.isHittable)
    }

    // MARK: - Finding and inviting people

    private func checkPeople(large: Bool) {
        let app = open("people-hub", large: large)
        let decline = app.buttons["Decline"].firstMatch
        let accept = app.buttons["Accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 10))
        let suffix = large ? "-large" : ""
        capture("people" + suffix, in: app)
        reveal(decline, in: app)
        let targets = [accept.frame.height, decline.frame.height]
        let invitation = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Invite contacts"
        )).firstMatch
        reveal(invitation, in: app)
        invitation.tap()
        let cancel = app.buttons["Not now"].firstMatch
        let choose = app.buttons["Choose a contact"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        capture("contact-education" + suffix, in: app)
        reveal(cancel, in: app)
        capture("contact-cancel" + suffix, in: app)
        let cancellationHeight = cancel.frame.height
        XCTAssertTrue(choose.exists)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        let qr = app.buttons["My QR"].firstMatch
        reveal(qr, in: app)
        qr.tap()
        let done = app.navigationBars["My QR"].buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        capture("profile-qr" + suffix, in: app)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        let hide = app.buttons["Hide suggestion for Elena Park"]
        reveal(hide, in: app)
        capture("suggestion" + suffix, in: app)
        XCTAssertTrue(accept.exists)
        for height in targets + [cancellationHeight, hide.frame.height, hide.frame.width] {
            XCTAssertGreaterThanOrEqual(height + 0.001, 44)
        }
    }

    func testPeopleAndPrivateInviteCancellation() {
        checkPeople(large: false)
    }

    func testPeopleAndPrivateInviteAtAccessibilitySize() {
        checkPeople(large: true)
    }

    func testFriendRequestCannotBeAnsweredTwiceWhileWaiting() {
        let app = open("people-hub", extra: ["--people-state=pending"])
        let accept = app.buttons["Accept"]
        let decline = app.buttons["Decline"]
        XCTAssertTrue(accept.waitForExistence(timeout: 6))
        XCTAssertFalse(accept.isEnabled)
        XCTAssertFalse(decline.isEnabled)
        XCTAssertTrue(app.buttons["My QR"].isEnabled)
        capture("people-request-waiting", in: app)
    }

    func testPeopleFailureKeepsInvitationAndSearchAvailable() {
        let app = open("people-hub", extra: ["--people-state=unavailable"])
        let status = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "People couldn’t load"
        )).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["My QR"].exists)
        capture("people-unavailable", in: app)
    }

    func testInvitationScrollWithMotionEnabled() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-people-hub-design-qa",
            "--people-state=unavailable", "--ui-testing-accessibility-xxxl"
        ]
        app.launch()
        let invite = app.buttons["Create invite link"].firstMatch
        XCTAssertTrue(invite.waitForExistence(timeout: 7))
        let mugsy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mugsy,")).firstMatch
        try XCTSkipUnless(mugsy.exists && mugsy.isHittable && !invite.isHittable,
                          "Requires the large-text viewport with Mugsy visible above the fold")
        let y = invite.frame.minY
        mugsy.swipeUp(velocity: .slow)
        capture("invite-mugsy-swipe", in: app)
        XCTAssertLessThan(invite.frame.minY, y - 10)
    }

    func testInvitationFailureRetainsRetryAndCanClose() {
        for state in ["unavailable", "contact-error"] {
            let app = open("people-hub", large: true, extra: ["--people-state=\(state)"])
            if state == "unavailable" {
                let invite = app.buttons["Create invite link"].firstMatch
                XCTAssertTrue(invite.waitForExistence(timeout: 7))
                capture("invite-initial", in: app)
                if !invite.isHittable {
                    let initialY = invite.frame.minY
                    app.swipeUp(velocity: .slow)
                    capture("invite-scrolled", in: app)
                    XCTAssertLessThan(invite.frame.minY, initialY - 10)
                }
                reveal(invite, in: app)
                invite.tap()
            }
            let retry = app.buttons["Retry"].firstMatch
            XCTAssertTrue(retry.waitForExistence(timeout: 6))
            reveal(retry, in: app)
            XCTAssertGreaterThanOrEqual(retry.frame.height + 0.001, 44)
            capture("invitation-\(state)", in: app)
            retry.tap()
            XCTAssertTrue(retry.waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["Open Messages"].exists)
            XCTAssertFalse(app.buttons["Choose someone to invite"].exists)
            app.navigationBars[state == "unavailable" ? "Invite" : "Private invitation"].buttons["Done"].tap()
            XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
        }
    }

    // MARK: - Profile tabs and places

    func testProfileTabsAndFavoriteEditorCancellation() {
        let app = open("editorial-owner-profile")
        let menu = app.buttons["More profile actions"]
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        capture("profile-owner", in: app)
        let menuHeight = menu.frame.height
        let editHeight = edit.frame.height
        reveal(edit, in: app)
        edit.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        capture("profile-favorite-editor", in: app)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        let rail = [
            ("Public cafes", "cafes"), ("Public exploration map", "map"),
            ("Tagged Mugshots", "tagged"), ("Public Mugshots", "sips")
        ]
        for (title, name) in rail {
            let tab = app.buttons[title].firstMatch
            reveal(tab, in: app)
            tab.tap()
            XCTAssertTrue(tab.isSelected)
            XCTAssertGreaterThanOrEqual(tab.frame.height + 0.001, 44)
            if name == "map" {
                XCTAssertTrue(app.staticTexts["3 cafes"].firstMatch.waitForExistence(timeout: 5))
            }
            if name == "cafes", tab.frame.midY > app.frame.height * 0.4 {
                app.swipeUp(velocity: .slow)
            }
            if name == "map" {
                revealProfileMap(in: app, below: tab)
            }
            capture("profile-\(name)", in: app)
        }
        XCTAssertGreaterThanOrEqual(menuHeight + 0.001, 44)
        XCTAssertGreaterThanOrEqual(editHeight + 0.001, 44)
    }

    private func revealProfileMap(in app: XCUIApplication, below tab: XCUIElement) {
        // A swipe across the map moves its center. Scroll from the profile
        // instead, and leave a fully visible map alone on regular widths.
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 5))
        if map.frame.maxY > app.frame.maxY {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let startY = min(tab.frame.midY, app.frame.height - 60)
            let start = origin.withOffset(CGVector(dx: app.frame.midX, dy: startY))
            let end = origin.withOffset(CGVector(dx: app.frame.midX, dy: 115))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    func testProfileMapMarkerOpensTheMatchingCafe() {
        let app = open("editorial-owner-profile")
        let tab = app.buttons["Public exploration map"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        reveal(tab, in: app)
        tab.tap()
        XCTAssertTrue(app.staticTexts["3 cafes"].firstMatch.waitForExistence(timeout: 5))
        revealProfileMap(in: app, below: tab)
        let pin = app.buttons["profile.map.pin.C1000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(pin.waitForExistence(timeout: 8))
        XCTAssertTrue(pin.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(pin.label, "Bad Bunnies Coffee")
        capture("profile-map-target", in: app)
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 21, dy: 0)).tap()
        let detail = app.descendants(matching: .any).matching(identifier: "cafe.detail.sheet").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.staticTexts["Bad Bunnies Coffee"].firstMatch.exists)
        capture("profile-map-detail", in: app)
    }

    func testVisitorProfileAtAccessibilitySize() {
        let app = open("editorial-profile", large: true)
        let tab = app.buttons["Public cafes"].firstMatch
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Favorite Spots"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Edit profile"].exists)
        XCTAssertFalse(app.buttons["More profile actions"].exists)
        capture("profile-visitor-large", in: app)
        reveal(tab, in: app)
        tab.tap()
        XCTAssertTrue(tab.isSelected)
        capture("profile-cafes-large", in: app)
    }

    private func profile(_ state: String, large: Bool = false) -> XCUIApplication {
        open("editorial-owner-profile", large: large, extra: ["--profile-state=\(state)"])
    }

    // MARK: - Receipt audiences

    func testSavedCafeReceiptShowsPrivateUntilPublicSharingIsConfirmed() {
        let app = profile("pendingAudience")
        let audience = app.staticTexts["logASipV3.confirmedAudience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 6))
        capture("receipt-pending", in: app)
        XCTAssertTrue(audience.label.hasPrefix("Private at last check"))
        XCTAssertTrue(audience.label.contains("You chose Everyone"))
        XCTAssertFalse(audience.label.contains("This sip is public"))
    }

    func testRestoredReceiptDoesNotGuessTheAudience() {
        let app = profile("missingAudience")
        let audience = app.staticTexts["logASipV3.confirmedAudience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 6))
        capture("receipt-missing", in: app)
        XCTAssertTrue(audience.label.hasPrefix("Everyone selected"))
        XCTAssertTrue(audience.label.contains("hasn’t been confirmed"))
        XCTAssertFalse(audience.label.contains("This sip is public"))
    }

    func testPrivateFollowUpReceiptExplainsTheAudienceCanChange() {
        let app = profile("pendingFollowUp")
        let audience = app.staticTexts["logASipV3.confirmedAudience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 6))
        capture("visit-receipt-private", in: app)
        XCTAssertTrue(audience.label.hasPrefix("Private at last check"))
        XCTAssertTrue(audience.label.contains("visit’s audience"))
        XCTAssertFalse(audience.label.contains("Only you"))
        let share = app.buttons["Share"].firstMatch
        reveal(share, in: app)
        share.tap()
        let warning = app.staticTexts["logASipV3.shareAudienceWarning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 4))
        XCTAssertTrue(warning.label.contains("visit’s audience"))
        XCTAssertFalse(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "stays Private")
        ).firstMatch.exists)
        capture("visit-artwork-private", in: app)
    }

    func testWiderReturnedAudienceStaysVisibleInArtworkPreview() {
        let app = profile("broaderAudience")
        let audience = app.staticTexts["logASipV3.confirmedAudience"].firstMatch
        XCTAssertTrue(audience.waitForExistence(timeout: 6))
        capture("receipt-broader", in: app)
        XCTAssertTrue(audience.label.hasPrefix("Everyone at last check"))
        XCTAssertTrue(audience.label.contains("You chose Private"))
        let customize = app.buttons["Share"].firstMatch
        reveal(customize, in: app)
        customize.tap()
        let warning = app.staticTexts["logASipV3.shareAudienceWarning"].firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.hasPrefix("Everyone at last check"))
        capture("receipt-artwork", in: app)
        XCTAssertFalse(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "stays Private")
        ).firstMatch.exists)
    }

    // MARK: - Profile and favorite cafes

    func testLongIdentityAndTextOnlyPublicGrid() {
        let app = profile("long", large: true)
        let friends = app.buttons["152 Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 8))
        capture("profile-long", in: app)
        let height = friends.frame.height
        let spot = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "Wildflower Coffee"
        )).firstMatch
        reveal(spot, in: app)
        capture("profile-long-spots", in: app)
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open ")).firstMatch
        reveal(tile, in: app)
        capture("profile-long-tiles", in: app)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
        XCTAssertGreaterThanOrEqual(spot.frame.height + 0.001, 44)
    }

    func testProfileFavoriteChangesStayLocalUntilSave() {
        let app = profile("empty")
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        capture("profile-empty", in: app)
        add.tap()
        let newSpot = app.buttons["Add a favorite spot"]
        XCTAssertTrue(newSpot.waitForExistence(timeout: 5))
        capture("profile-spots-empty", in: app)
        reveal(newSpot, in: app)
        newSpot.tap()
        let next = app.buttons["Choose cafe"]
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        XCTAssertFalse(next.isEnabled)
        let best = app.buttons["Best coffee"].firstMatch
        reveal(best, in: app)
        let height = best.frame.height
        best.tap()
        XCTAssertTrue(next.isEnabled)
        capture("profile-descriptor", in: app)
        next.tap()
        let back = app.buttons["Back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        capture("profile-cafe-choice", in: app)
        back.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(newSpot.waitForNonExistence(timeout: 5))
        XCTAssertTrue(add.exists)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testFavoriteSpotsFreezeDuringSaveAndRetainRowsAfterError() {
        for state in ["spots-saving", "spots-error"] {
            let app = profile(state)
            let edit = app.buttons["Edit"].firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 8))
            reveal(edit, in: app)
            edit.tap()
            let pending = state == "spots-saving"
            let control = app.buttons[pending ? "Saving…" : "Save"]
            let cancel = app.buttons["Cancel"].firstMatch
            let first = app.buttons["Actions for Bad Bunnies Coffee"]
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertEqual(control.isEnabled, !pending)
            XCTAssertEqual(cancel.isEnabled, !pending)
            XCTAssertTrue(first.exists)
            XCTAssertEqual(first.isEnabled, !pending)
            capture("profile-" + state, in: app)
            if !pending {
                XCTAssertTrue(app.staticTexts["Favorite Spots not saved"].firstMatch.exists)
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
            }
        }
    }

    func testFavoriteCategoriesAtAccessibilitySize() {
        let app = profile("empty", large: true)
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        reveal(add, in: app)
        add.tap()
        let newSpot = app.buttons["Add a favorite spot"].firstMatch
        XCTAssertTrue(newSpot.waitForExistence(timeout: 5))
        reveal(newSpot, in: app)
        newSpot.tap()
        let option = app.buttons["Favorite spot category: Vibe"]
        XCTAssertTrue(app.buttons["Choose cafe"].waitForExistence(timeout: 5))
        capture("profile-categories-large", in: app)
        reveal(option, in: app)
        option.tap()
        let pick = app.buttons["Quiet morning"].firstMatch
        reveal(pick, in: app)
        // A partly visible last row may still be hittable under the Home indicator.
        for _ in 0..<3 where pick.frame.maxY > app.frame.maxY - 8 {
            app.swipeUp(velocity: .slow)
        }
        let originalHeight = pick.frame.height
        XCTAssertLessThanOrEqual(pick.frame.maxY, app.frame.maxY)
        capture("profile-description-before", in: app)
        pick.tap()
        XCTAssertTrue(pick.wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertEqual(pick.frame.height, originalHeight, accuracy: 1)
        capture("profile-description-large", in: app)
        XCTAssertTrue(app.buttons["Choose cafe"].isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(option.waitForNonExistence(timeout: 4))
    }

    func testEditFavoriteAndReorderWithoutPublishing() {
        let app = open("editorial-owner-profile")
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        reveal(edit, in: app)
        edit.tap()
        let actions = app.buttons["Actions for Bad Bunnies Coffee"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        let menuHeight = actions.frame.height
        actions.tap()
        let down = app.buttons["Move later"].firstMatch
        XCTAssertTrue(down.waitForExistence(timeout: 4))
        down.tap()
        let other = app.buttons["Actions for Sightsee"]
        XCTAssertTrue(other.waitForExistence(timeout: 4))
        capture("profile-reordered", in: app)
        XCTAssertGreaterThan(actions.frame.minY, other.frame.minY)
        let reason = app.buttons["Best coffee"].firstMatch
        let reasonHeight = reason.frame.height
        reason.tap()
        let custom = app.buttons["Favorite spot category: Make it yours"]
        XCTAssertTrue(custom.waitForExistence(timeout: 4))
        reveal(custom, in: app)
        custom.tap()
        let entry = app.textFields.firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.tap()
        app.typeText("Perfect foam")
        capture("profile-custom", in: app)
        assertFieldClearsKeyboard(entry, in: app, inset: 8)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForNonExistence(timeout: 4))
        focusInsideFieldEdge(entry, in: app)
        XCTAssertEqual(entry.value as? String, "Perfect foam")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(custom.waitForNonExistence(timeout: 5))
        XCTAssertTrue(reason.exists)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(actions.waitForNonExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        XCTAssertLessThan(actions.frame.minY, other.frame.minY)
        for height in [menuHeight, reasonHeight] {
            XCTAssertGreaterThanOrEqual(height + 0.001, 44)
        }
    }

    // MARK: - Profile editing and safety

    func testEditProfileRejectsMissingNameAndCancels() {
        let app = open("editorial-owner-profile")
        let edit = app.buttons["Edit profile"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        let name = app.textFields["Your name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        let photo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Change profile photo")).firstMatch
        XCTAssertTrue(photo.exists)
        XCTAssertTrue(photo.label.contains("right away"))
        XCTAssertLessThan(name.frame.midY, photo.frame.minY)
        XCTAssertLessThan(app.textFields["username"].frame.midY, photo.frame.minY)
        XCTAssertEqual(name.label, "Display name")
        capture("profile-editor", in: app)
        let save = app.buttons["Save profile"]
        XCTAssertTrue(save.isEnabled)
        reveal(name, in: app)
        name.tap()
        let length = (name.value as? String)?.count ?? 0
        XCTAssertGreaterThan(length, 0)
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length))
        XCTAssertFalse(save.isEnabled)
        capture("profile-editor-invalid", in: app)
        assertFieldClearsKeyboard(name, in: app, inset: 13)
        app.typeText("Avery")
        XCTAssertTrue(save.isEnabled)
        capture("profile-editor-corrected", in: app)
        assertFieldClearsKeyboard(name, in: app, inset: 13)
        if app.keyboards.firstMatch.exists && app.buttons["Done"].firstMatch.exists {
            app.buttons["Done"].firstMatch.tap()
        }
        reveal(save, in: app)
        capture("profile-editor-end", in: app)
        tapInsideToolbarEdge(app.buttons["Cancel"].firstMatch)
        XCTAssertTrue(save.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["amanda"].firstMatch.exists)
    }

    func testTappingInsideTheProfileFieldBorderFocusesOnlyThatField() {
        let app = profile("edit")
        let name = app.textFields["Your name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        reveal(name, in: app)
        focusInsideFieldEdge(name, in: app)
        name.typeText(" Lee")
        XCTAssertTrue((name.value as? String)?.contains("Lee") == true)
        assertFieldClearsKeyboard(name, in: app, inset: 13)
        app.buttons["Done"].firstMatch.tap()
        let handle = app.textFields["username"].firstMatch
        XCTAssertEqual(handle.label, "Username")
        reveal(handle, in: app)
        focusInsideFieldEdge(handle, in: app)
        handle.typeText("x")
        XCTAssertTrue((handle.value as? String)?.contains("x") == true)
        assertFieldClearsKeyboard(handle, in: app, inset: 13)
        capture("profile-handle", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(handle.waitForNonExistence(timeout: 5))
    }

    func testOptionalProfileFieldsKeepTheirNameAndClearTheKeyboard() {
        let app = profile("edit")
        let city = app.textFields["City"].firstMatch
        let website = app.textFields["https://..."].firstMatch
        XCTAssertTrue(city.waitForExistence(timeout: 6))
        for (field, label) in [(city, "Location"), (website, "Website")] {
            reveal(field, in: app)
            XCTAssertEqual(field.label, label)
            focusInsideFieldEdge(field, in: app)
            app.typeText("x")
            XCTAssertTrue((field.value as? String)?.lowercased().contains("x") == true)
            assertFieldClearsKeyboard(field, in: app, inset: 13)
            app.buttons["Done"].firstMatch.tap()
        }
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(city.waitForNonExistence(timeout: 5))
    }

    func testProfileAndFriendsFallbacksHaveACloseAction() {
        let app = open("editorial-owner-profile")
        let friends = app.buttons["152 Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 8))
        friends.tap()
        XCTAssertTrue(app.staticTexts["Friends unavailable"].firstMatch.waitForExistence(timeout: 10))
        capture("profile-friends-error", in: app)
        let done = app.buttons["Done"].firstMatch
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 4))
        app.buttons["More profile actions"].tap()
        app.buttons["Preview as Everyone"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Profile unavailable"].firstMatch.waitForExistence(timeout: 10))
        capture("profile-preview-error", in: app)
        XCTAssertTrue(app.navigationBars["Preview as Everyone"].exists)
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(friends.isHittable)
    }

    func testProfileLinkCanCloseWithoutAConnection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion"]
        // open(_:) launches the app afresh with this URL.
        app.open(URL(string: "mugshot://profile/fixture_reader")!)
        XCTAssertTrue(app.staticTexts["Profile unavailable"].firstMatch.waitForExistence(timeout: 10))
        capture("profile-link-offline", in: app)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
    }

    func testBlockedProfileKeepsJournalPrivate() {
        let app = profile("blocked", large: true)
        let unblock = app.buttons["Unblock"].firstMatch
        XCTAssertTrue(unblock.waitForExistence(timeout: 8))
        capture("profile-blocked", in: app)
        XCTAssertFalse(app.buttons["Profile safety actions"].exists)
        XCTAssertFalse(app.buttons["Public Mugshots"].exists)
        XCTAssertFalse(app.buttons["152 Friends"].exists)
        reveal(unblock, in: app)
        capture("profile-unblock", in: app)
        XCTAssertGreaterThanOrEqual(unblock.frame.height + 0.001, 44)
    }

    func testProfileRequestAndCancelBlock() {
        let app = profile("incoming")
        let decline = app.buttons["Decline request"].firstMatch
        XCTAssertTrue(decline.waitForExistence(timeout: 8))
        reveal(decline, in: app)
        capture("profile-incoming", in: app)
        let target = decline.frame.height
        tapInsideToolbarEdge(app.buttons["Profile safety actions"].firstMatch)
        app.buttons["Block user"].firstMatch.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Block · Remove Recipe Copies"].exists)
        XCTAssertTrue(app.buttons["Block · Keep Recipe Copies"].exists)
        capture("profile-block-cancel", in: app)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        XCTAssertTrue(decline.isEnabled)
        XCTAssertGreaterThanOrEqual(target + 0.001, 44)
    }

    func testTastePassportAudienceAndExplanation() {
        let app = profile("passport", large: true)
        let link = app.buttons["Why am I seeing this Taste Passport?"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        capture("passport-descriptors", in: app)
        reveal(link, in: app)
        capture("passport-visibility", in: app)
        let height = link.frame.height
        link.tap()
        XCTAssertTrue(app.navigationBars["About Taste Passport"].waitForExistence(timeout: 6))
        capture("passport-reason", in: app)
        let separation = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "A separate audience"
        )).firstMatch
        reveal(separation, in: app)
        capture("passport-separation", in: app)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testEditProfileAtAccessibilitySize() {
        let app = profile("edit", large: true)
        let name = app.textFields["Your name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        capture("profile-editor-large", in: app)
        reveal(name, in: app)
        name.tap()
        app.typeText(" Lee")
        XCTAssertTrue((name.value as? String)?.contains("Lee") == true)
        capture("profile-editor-typing-large", in: app)
        assertFieldClearsKeyboard(name, in: app, inset: 13)
        if app.keyboards.firstMatch.exists {
            app.buttons["Done"].firstMatch.tap()
        }
        let save = app.buttons["Save profile"]
        reveal(save, in: app)
        capture("profile-editor-end-large", in: app)
        XCTAssertTrue(save.isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    func testLocalProfileLargeText() {
        let app = profile("local", large: true)
        let recent = app.buttons["Recent"].firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10))
        capture("profile-local-large", in: app)
        reveal(recent, in: app)
        let favorites = app.buttons["Favorites"].firstMatch
        if favorites.frame.maxX > app.frame.maxX - 16 {
            let y = recent.frame.midY / app.frame.height
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: y))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTAssertTrue(favorites.isHittable)
        favorites.tap()
        XCTAssertTrue(favorites.isSelected)
        XCTAssertGreaterThanOrEqual(favorites.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(favorites.frame.maxX, app.frame.maxX)
        let cafe = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Mugshot Test Cafe"
        )).firstMatch
        reveal(cafe, in: app)
        if cafe.frame.midY > app.frame.midY { app.swipeUp(velocity: .slow) }
        capture("profile-local-spots-large", in: app)
    }

    // MARK: - Sharing previews

    func testPublicProfileArtworkFormatsAndClose() {
        checkProfileArtwork(large: false)
    }

    func testProfileArtworkAtAccessibilitySize() {
        checkProfileArtwork(large: true)
    }

    private func checkProfileArtwork(large: Bool) {
        let app = profile("share", large: large)
        let suffix = large ? "-large" : ""
        let close = app.buttons["Close profile sharing"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        let height = close.frame.height
        let post = app.buttons["Post"]
        let story = app.buttons["Story"]
        XCTAssertTrue(story.isSelected)
        capture("profile-story" + suffix, in: app)
        reveal(post, in: app)
        post.tap()
        XCTAssertTrue(post.isSelected)
        XCTAssertFalse(story.isSelected)
        capture("profile-share-post" + suffix, in: app)
        reveal(close, in: app)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testLocalProfileDestinations() {
        let app = profile("local")
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        capture("profile-local", in: app)
        for (label, suffix) in [("Recent", "recent"), ("Top Cafes", "top"), ("Favorites", "favorites"), ("Wishlist", "wishlist")] {
            let tab = app.buttons[label].firstMatch
            reveal(tab, in: app)
            tab.tap()
            XCTAssertTrue(tab.isSelected)
            capture("profile-local-" + suffix, in: app)
            if label == "Favorites" {
                XCTAssertFalse(app.buttons["Log a Sip"].exists)
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(
                    format: "label CONTAINS %@", "Mugshot Test Cafe"
                )).firstMatch.exists)
            }
        }
        reveal(settings, in: app)
        settings.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
    }

    private func reviewSharing(_ state: String, large: Bool) {
        let app = profile(state, large: large)
        let share = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Share Mugshot post"
        )).firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let suffix = state + (large ? "-large" : "")
        capture("post-" + suffix, in: app)
        let note = app.buttons["Field Note"]
        let format = app.buttons["Post"]
        reveal(format, in: app)
        format.tap()
        XCTAssertTrue(format.isSelected)
        reveal(note, in: app)
        note.tap()
        XCTAssertTrue(note.isSelected)
        if state == "post" {
            let image = app.buttons["Use photo 2 as the lead photo"]
            reveal(image, in: app)
            image.tap()
            XCTAssertTrue(image.isSelected)
        }
        capture("post-options-" + suffix, in: app)
        reveal(share, in: app)
        XCTAssertGreaterThanOrEqual(share.frame.height + 0.001, 44)
        share.tap()
        let alert = app.alerts["Share beyond your Mugshot audience?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        XCTAssertTrue(alert.buttons["Continue"].exists)
        capture("post-warning-" + suffix, in: app)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
        XCTAssertTrue(note.isSelected)
        XCTAssertTrue(format.isSelected)
        capture("post-after-cancel-" + suffix, in: app)
        let done = app.buttons["Done"].firstMatch
        reveal(done, in: app)
        let doneHeight = done.frame.height
        done.tap()
        XCTAssertTrue(share.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(doneHeight + 0.001, 44)
    }

    func testPrivateCollageAndExternalAudienceCancellation() {
        reviewSharing("post", large: false)
    }

    func testFriendsArtworkRequiresAcknowledgment() {
        reviewSharing("friends", large: false)
    }

    func testTextOnlyArtworkAtAccessibilitySize() {
        reviewSharing("text", large: true)
    }
}
