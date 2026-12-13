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
            if name == "cafes" || name == "map" {
                let y = tab.frame.midY
                if y > app.frame.height * 0.4 {
                    app.swipeUp(velocity: .slow)
                }
            }
            capture("profile-\(name)", in: app)
        }
        XCTAssertGreaterThanOrEqual(menuHeight + 0.001, 44)
        XCTAssertGreaterThanOrEqual(editHeight + 0.001, 44)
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
        pick.tap()
        XCTAssertTrue(pick.isSelected)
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

    func testEditProfileRejectsMissingNameAndCancels() {
        let app = open("editorial-owner-profile")
        let edit = app.buttons["Edit profile"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        let name = app.textFields["Your name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6))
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
        app.typeText("Avery")
        XCTAssertTrue(save.isEnabled)
        if app.keyboards.firstMatch.exists && app.buttons["Done"].firstMatch.exists {
            app.buttons["Done"].firstMatch.tap()
        }
        reveal(save, in: app)
        capture("profile-editor-end", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["amanda"].firstMatch.exists)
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
        app.buttons["Profile safety actions"].firstMatch.tap()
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
