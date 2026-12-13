import UIKit
import XCTest

final class NativeDesignAuditUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    @MainActor
    private func launch(_ args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset"] + args
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func openShortcut(_ destination: String, signedOut: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion"]
        // UI fixtures skip session restoration. An unconfigured service gives
        // this isolated shell a settled status without opening an account.
        // Ignore a persisted shortcut left by a different, cancelled fixture.
        app.launchEnvironment["MUGSHOT_SUPABASE_URL"] = "fixture://unconfigured"
        app.launchArguments += ["-MugshotSystemEntry.pendingRoute.v1", "none"]
        if signedOut { app.launchArguments += ["--ui-testing-signed-out", "--saved-audit-scenario=populated"] }
        app.open(URL(string: "mugshot://\(destination)")!)
        return app
    }

    @MainActor
    func testWidgetAndShortcutDestinations() {
        for context in ["cafe", "home"] {
            let app = openShortcut("\(context)-sip")
            let option = app.buttons["logASipV3.context.\(context)"]
            XCTAssertTrue(option.waitForExistence(timeout: 8))
            XCTAssertTrue(option.isSelected)
            let action = context == "cafe" ? "logASipV3.photoFallback.missed" : "logASipV3.home.quickLog"
            XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 4))
            capture("shortcut-\(context)", in: app)
            app.terminate()
        }
        let camera = openShortcut("camera")
        let library = camera.buttons["Choose from Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        XCTAssertTrue(camera.buttons["Take Photo"].firstMatch.isHittable)
        capture("shortcut-camera", in: camera)
        if camera.buttons["Cancel"].firstMatch.exists {
            camera.buttons["Cancel"].firstMatch.tap()
        } else {
            // Regular-width confirmation popovers dismiss on an outside tap.
            camera.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.12)).tap()
        }
        XCTAssertTrue(library.waitForNonExistence(timeout: 4))
        XCTAssertTrue(camera.buttons["logASipV3.context.cafe"].isSelected)
        camera.terminate()

        let journal = openShortcut("journal")
        let tab = journal.buttons["mugshot.tab.journal"]
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        XCTAssertTrue(journal.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        XCTAssertTrue(tab.isSelected)
        capture("shortcut-journal", in: journal)
    }

    @MainActor
    func testUnavailableShortcutsLeaveTheCurrentTabIntact() {
        for route in ["repeat-sip", "brew-recipe"] {
            let app = openShortcut(route)
            let alert = app.alerts["Couldn’t open that shortcut"]
            XCTAssertTrue(alert.waitForExistence(timeout: 8))
            let expected = route == "repeat-sip" ? "Save a sip first" : "Save a recipe first"
            XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", expected)).firstMatch.exists)
            capture("shortcut-\(route)", in: app)
            alert.buttons["OK"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
            XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
            app.terminate()
        }
    }

    @MainActor
    func testSignedOutShortcutOffersAnAccountBeforeOpeningTheComposer() {
        let app = openShortcut("home-sip", signedOut: true)
        XCTAssertTrue(app.staticTexts["Keep this sip in your journal"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["logASipV3.context.home"].exists)
        capture("shortcut-account", in: app)
        app.buttons["Keep exploring"].tap()
        XCTAssertTrue(app.buttons["mugshot.tab.saved"].isSelected)
    }

    @MainActor
    func testFriendPreviewAndClusterKeepPlaceAndScoreReadable() throws {
        continueAfterFailure = true
        for cluster in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-map-controls",
                                   "--ui-testing-accessibility-xxxl"]
            if cluster { app.launchArguments.append("--cluster-list") }
            app.launch()
            let name = "The Archive Coffee Bar Inside the Museum of Contemporary Craft"
            let target = cluster ? app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch
                                 : app.buttons["Swipe up or tap for cafe details"]
            XCTAssertTrue(target.waitForExistence(timeout: 6))
            capture(cluster ? "map-cluster" : "map-friends", in: app)
            XCTAssertTrue(target.isHittable)
            if cluster {
                XCTAssertEqual(target.label.components(separatedBy: "Friends’ sip avg 4.5").count, 2)
            }
            XCTAssertGreaterThanOrEqual(target.frame.height, 44)
            if !cluster {
                let close = app.buttons["Close friend cafe preview"]
                XCTAssertTrue(close.isHittable)
                XCTAssertGreaterThanOrEqual(close.frame.height, 44)
                let info = app.scrollViews["map.friend.info"]
                XCTAssertTrue(info.exists)
                let friend = app.otherElements["Jordan McKenzie, 2 sips"].firstMatch
                for _ in 0..<4 where !friend.isHittable { info.swipeUp(velocity: .slow) }
                XCTAssertTrue(friend.isHittable)
                capture("map-friends-scrolled", in: app)
            }
            try app.performAccessibilityAudit(for: [.textClipped, .hitRegion, .sufficientElementDescription])
            target.tap()
            XCTAssertTrue(app.staticTexts[cluster ? name : "Opened"].waitForExistence(timeout: 4))
            app.terminate()
        }
    }

    @MainActor
    func testFriendPreviewSupportsSwipeAndDismiss() {
        for open in [true, false] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-map-controls"]
            app.launch()
            let header = app.staticTexts["Friends who logged a sip here"]
            XCTAssertTrue(header.waitForExistence(timeout: 6))
            let close = app.buttons["Close friend cafe preview"]
            XCTAssertGreaterThanOrEqual(close.frame.width, 44)
            if open {
                capture("map-friends-standard", in: app)
                // A swipe on the 16 pt label can travel less than the 50 pt gesture threshold.
                let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -110)))
            } else {
                close.tap()
            }
            XCTAssertTrue(app.staticTexts[open ? "Opened" : "Closed"].waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor
    func testSavePhasesKeepSubmissionDisabled() {
        for (phase, label) in [
            ("checking", "Checking sharing"), ("saving", "Saving · Friends"),
            ("finishing", "Finishing save"), ("repair", "Retry · Friends")
        ] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--publish-preview=" + phase]
            app.launch()
            let button = app.buttons["logASipV3.primaryAction"]
            XCTAssertTrue(button.waitForExistence(timeout: 6))
            capture("publish-" + phase, in: app)
            XCTAssertTrue(button.label.contains(label), button.label)
            XCTAssertFalse(button.isEnabled)
            XCTAssertEqual(button.label.contains("Already posted"), phase == "finishing")
            XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
            if phase == "repair" {
                XCTAssertTrue(app.buttons["Replace photos"].isHittable)
                XCTAssertTrue(app.buttons["Discard interrupted save"].isHittable)
            }
        }
    }

    @MainActor
    func testRecoverySeparatesIncompleteFromPublished() {
        for phase in ["queued", "waiting", "processing", "failed", "unavailable"] {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-testing", "--ui-testing-reset", "--ui-testing-recovery-banner-design-qa",
                "--recovery-preview=" + phase
            ]
            if phase == "failed" { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
            app.launch()
            let banner = app.otherElements["automaticSipRecoveryBanner"]
            XCTAssertTrue(banner.waitForExistence(timeout: 6))
            capture("recovery-" + phase, in: app)
            XCTAssertFalse(app.buttons["Finish"].exists)
            if phase == "failed" {
                let status = app.staticTexts["Save needs attention"]
                XCTAssertEqual(status.value as? String, "A saved photo is missing. Review this sip to continue.")
                XCTAssertLessThanOrEqual(banner.frame.height, app.frame.height * 0.5)
                XCTAssertTrue(app.buttons["Retry"].isHittable)
                XCTAssertTrue(app.buttons["Review"].isHittable)
            }
            let needsReview = phase == "failed" || phase == "unavailable"
            XCTAssertEqual(app.buttons["Review"].exists, needsReview)
            XCTAssertEqual(app.buttons["Retry"].exists, needsReview)
            if needsReview {
                app.buttons["Review"].tap()
                XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4))
                capture("review-" + phase, in: app)
                XCTAssertFalse(app.staticTexts["Server publication confirmed"].exists)
                app.buttons["Done"].tap()
            }
        }
    }

    @MainActor
    func testDetailPhotoCropsAndAccessibleLabels() throws {
        for (crop, ratio) in [("portrait", 0.75), ("wide", 1.5)] {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-testing", "--ui-testing-reset", "--ui-testing-sip-detail-design-qa",
                "--ui-testing-sip-detail-photo-design-qa", "--preview-crop=" + crop
            ]
            app.launch()
            let first = app.buttons["sip.detail.photo.0"]
            XCTAssertTrue(first.waitForExistence(timeout: 6))
            capture("detail-" + crop, in: app)
            XCTAssertEqual(first.label, "Photo")
            let height = first.frame.height
            XCTAssertEqual(first.frame.width / height, ratio, accuracy: 0.01)
            if crop == "wide" {
                try audit(app, name: "Detail")
            }
            first.swipeLeft()
            let next = app.buttons["sip.detail.photo.1"]
            XCTAssertTrue(next.waitForExistence(timeout: 4))
            XCTAssertEqual(next.frame.height, height, accuracy: 1)
            next.swipeRight()
            first.tap()
            let close = app.buttons["Close photo viewer"]
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            capture("viewer-" + crop, in: app)
            close.tap()
            XCTAssertTrue(first.waitForExistence(timeout: 4))
            app.terminate()
        }
    }

    @MainActor
    private func audit(_ app: XCUIApplication, name: String) throws {
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
            let element = issue.element.map { "\($0.debugDescription) \($0.frame) \($0.label)" }
            let diagnostic = XCTAttachment(string: "\(issue.detailedDescription)\n\(element ?? "Unattributed")")
            diagnostic.name = "\(name) accessibility"
            diagnostic.lifetime = .keepAlways
            self.add(diagnostic)
            return false
        }
    }

    @MainActor
    func testDetailPhotoPagerZoomAndDismiss() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-sip-detail-design-qa",
            "--ui-testing-sip-detail-photo-design-qa", "--ui-testing-reduce-motion"
        ]
        app.launch()
        let detail = app.scrollViews["sip.detail.screen"]
        XCTAssertTrue(detail.waitForExistence(timeout: 6))
        let first = app.descendants(matching: .any)["sip.detail.photo.0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        capture("detail-photo", in: app)
        first.swipeLeft()
        let second = app.descendants(matching: .any)["sip.detail.photo.1"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        second.tap()
        let close = app.buttons["Close photo viewer"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 of 3"].exists)
        capture("viewer", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44)).doubleTap()
        let reset = app.buttons["Reset photo zoom"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))
        app.buttons["Show photo 3"].tap()
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 3))
        capture("viewer-third", in: app)
        close.tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 3))
        XCTAssertTrue(second.isHittable)
    }

    @MainActor
    func testFeedSearchClearAndReturnFromDetail() {
        let app = launch(["--saved-audit-scenario=populated", "--ui-testing-reduce-motion"])
        app.buttons["mugshot.tab.feed"].tap()
        let search = app.buttons["Search feed"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let field = app.textFields["Search sips"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("hhqqz")
        capture("feed-no-result", in: app)
        let clear = app.buttons["Clear feed search"]
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44)
        clear.tap()
        XCTAssertNotEqual(field.value as? String, "hhqqz")
        field.typeText("flat white")
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        capture("feed-search", in: app)
        cancel.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 3))
        let open = app.buttons.matching(NSPredicate(format: "label == %@", "Open sip")).firstMatch
        for _ in 0..<5 where !open.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(open.isHittable)
        open.tap()
        let back = app.buttons["Back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        capture("feed-pushed", in: app)
        back.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
    }

    @MainActor
    func testPhotoOrganizerMaintainsCoverAndRemovesOnce() {
        let app = launch(["--ui-testing-photo-set"])
        app.buttons["mugshot.tab.add"].tap()
        let second = app.buttons["logASipV3.photos.thumbnail.1"]
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        second.tap()
        XCTAssertEqual(second.value as? String, "Cover")
        capture("photo-strip", in: app)
        let reorder = app.buttons["Reorder"]
        XCTAssertTrue(reorder.waitForExistence(timeout: 3))
        reorder.tap()
        XCTAssertTrue(app.navigationBars["Organize photos"].waitForExistence(timeout: 4))
        let cover = app.buttons["Current cover photo"]
        let remove = app.buttons["sip.organizer.remove.0"]
        for _ in 0..<4 where !remove.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(remove.isHittable)
        capture("photo-organizer", in: app)
        XCTAssertGreaterThanOrEqual(cover.frame.height, 44)
        XCTAssertGreaterThanOrEqual(remove.frame.width, 44)
        remove.tap()
        XCTAssertFalse(app.buttons["sip.organizer.remove.2"].exists)
        XCTAssertTrue(app.buttons["sip.organizer.remove.1"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["logASipV3.photos.thumbnail.0"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["logASipV3.photos.thumbnail.0"].value as? String, "Cover")
        XCTAssertFalse(app.buttons["logASipV3.photos.thumbnail.2"].exists)
        capture("photo-removed", in: app)
    }

    @MainActor
    func testEditorFailureIsVisibleFromToolbarAndRetainsCaption() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-edit-sip-design-qa", "--edit-preview-error"]
        app.launch()
        let top = app.navigationBars["Edit Sip"]
        XCTAssertTrue(top.waitForExistence(timeout: 6))
        let caption = app.descendants(matching: .any)["editSip.caption"].firstMatch
        let value = caption.value as? String
        XCTAssertTrue(value?.contains("Nook!") == true)
        top.buttons["Save"].tap()
        let error = app.staticTexts["editSip.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 3))
        capture("edit-error", in: app)
        XCTAssertLessThanOrEqual(error.frame.maxY, app.frame.height)
        XCTAssertEqual(caption.value as? String, value)
        XCTAssertTrue(top.buttons["Save"].isEnabled)
        XCTAssertTrue(top.buttons["Cancel"].isHittable)
    }

    @MainActor
    func testEditorRestrictsJournalAudienceAfterNarrowing() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-edit-sip-design-qa"]
        app.launch()
        let friends = app.buttons["editSip.post.friends"]
        let privatePost = app.buttons["editSip.post.private"]
        let everyone = app.buttons["editSip.post.everyone"]
        let privateNote = app.buttons["editSip.journal.private"]
        let explanation = app.staticTexts["editSip.audienceExplanation"]
        XCTAssertTrue(friends.waitForExistence(timeout: 6))
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(explanation.label.contains("public profile"))
        XCTAssertTrue(app.buttons["editSip.journal.friends"].isSelected)
        for _ in 0..<3 where !privatePost.isHittable { app.swipeUp(velocity: .slow) }
        privatePost.tap()
        XCTAssertTrue(privatePost.isSelected)
        XCTAssertTrue(privateNote.isSelected)
        XCTAssertFalse(app.buttons["editSip.journal.friends"].exists)
        XCTAssertTrue(explanation.label.contains("Only you"))
        capture("editor-private", in: app)
        everyone.tap()
        XCTAssertTrue(everyone.isSelected)
        XCTAssertTrue(privateNote.isSelected)
        XCTAssertTrue(explanation.label.contains("public"))
        XCTAssertTrue(app.buttons["editSip.journal.everyone"].exists)
        capture("editor-public", in: app)
        for _ in 0..<7 where !privateNote.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(privateNote.isHittable)
        capture("editor-journal", in: app)
    }

    @MainActor
    func testDetailConversationHasOneComposerAndKeepsUnsentText() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-sip-detail-design-qa",
            "--ui-testing-reduce-motion"
        ]
        app.launch()
        let screen = app.scrollViews["sip.detail.screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 6))
        capture("detail", in: app)
        let add = app.buttons["Add a thought"]
        for _ in 0..<7 where !add.isHittable { screen.swipeUp(velocity: .slow) }
        XCTAssertTrue(add.isHittable)
        capture("conversation", in: app)
        add.tap()
        let post = app.buttons["Post comment"]
        XCTAssertTrue(post.waitForExistence(timeout: 5))
        XCTAssertFalse(post.isEnabled)
        let input = app.textViews.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("Save me a seat")
        XCTAssertTrue(post.isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "Post comment").count, 1)
        capture("conversation-typing", in: app)
        screen.swipeDown()
        XCTAssertEqual(input.value as? String, "Save me a seat")
    }

    @MainActor
    func testLibraryAndJournal() {
        let app = launch(["--saved-audit-scenario=populated"])
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 4))
        capture("journal", in: app)
        app.swipeUp()
        capture("journal-lower", in: app)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["Feed"].waitForExistence(timeout: 4))
        capture("feed", in: app)
        app.swipeUp()
        capture("feed-lower", in: app)
        app.buttons["mugshot.tab.map"].tap()
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        capture("map", in: app)
        app.textFields["Search places"].tap()
        capture("map-search", in: app)
    }

    @MainActor
    func testInactiveTabsDoNotExposeDuplicateMemories() {
        let app = launch(["--saved-audit-scenario=populated"])
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.feed"].waitForExistence(timeout: 5))
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 4))
        capture("tab-isolation", in: app)
        XCTAssertFalse(app.staticTexts["mugshot.screen.title.feed"].exists)
        XCTAssertFalse(app.buttons["feed.scope.control"].firstMatch.exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: "Honey oat cortado").count, 1)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.feed"].waitForExistence(timeout: 5))
        capture("tab-return", in: app)
        XCTAssertFalse(app.staticTexts["Recent sips"].exists)
        XCTAssertFalse(app.staticTexts["mugshot.screen.title.saved"].exists)
        // The first memory is Private. Your Mix omits it and shows the
        // Friends entry from the same Journal exactly once.
        XCTAssertFalse(app.staticTexts["Honey oat cortado"].exists)
        let entry = "feed.localVisitCard.00000000-0000-4000-8010-000000000204"
        let open = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", entry, "Open sip"))
        XCTAssertEqual(open.count, 1)
    }

    @MainActor
    func testDockDragAndReturnPreserveSelection() {
        let app = launch(["--saved-audit-scenario=populated", "--ui-testing-reduce-motion"])
        let saved = app.buttons["mugshot.tab.saved"]
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(saved.isSelected)
        for tab in ["map", "feed", "add", "saved", "journal"] {
            let button = app.buttons["mugshot.tab." + tab]
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        saved.press(forDuration: 0.1, thenDragTo: journal)
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        XCTAssertTrue(journal.isSelected)
        let cafe = app.buttons["Cafe"].firstMatch
        XCTAssertTrue(cafe.isHittable)
        cafe.tap()
        XCTAssertTrue(cafe.isSelected)
        saved.tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.saved"].waitForExistence(timeout: 4))
        XCTAssertTrue(saved.isSelected)
        journal.tap()
        XCTAssertTrue(cafe.isSelected)
        capture("journal-filter", in: app)
    }

    @MainActor
    func testProfileSettings() {
        let app = launch()
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.buttons["Open your profile"].waitForExistence(timeout: 5))
        capture("journal-empty", in: app)
        app.buttons["Open your profile"].tap()
        let settings = app.buttons["Settings"]
        for _ in 0..<10 where !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.isHittable)
        capture("profile-settings", in: app)
        settings.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 4))
        capture("settings", in: app)
        app.swipeUp()
        capture("settings-lower", in: app)
        app.buttons["Done"].tap()
    }

    @MainActor
    func testCaptureContexts() {
        let app = launch()
        app.buttons["Add"].tap()
        XCTAssertTrue(app.buttons["logASipV3.context.cafe"].waitForExistence(timeout: 4))
        capture("add", in: app)
        app.buttons["logASipV3.context.elsewhere"].tap()
        capture("elsewhere", in: app)
        app.buttons["logASipV3.context.home"].tap()
        XCTAssertTrue(app.staticTexts["Start your Home sip"].waitForExistence(timeout: 4))
        capture("home", in: app)
        app.buttons["logASipV3.home.quickLog"].tap()
        XCTAssertTrue(app.staticTexts["Quick log"].waitForExistence(timeout: 4))
        capture("home-quick", in: app)
    }

    @MainActor
    func testJournalMemoryVariants() {
        for (name, args) in [
            ("photo", [String]()),
            ("without-photo", ["--journal-without-photo"]),
            ("long-text", ["--journal-long-text"]),
            ("missing-file", ["--journal-missing-file"])
        ] {
            let app = launch(["--saved-audit-scenario=populated"] + args)
            app.buttons["mugshot.tab.journal"].tap()
            XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 4))
            let drink = name == "long-text" ? "Iced brown sugar and toasted sesame oat cortado" : "Honey oat cortado"
            XCTAssertTrue(app.staticTexts[drink].firstMatch.waitForExistence(timeout: 4))
            capture("memory-" + name, in: app)
            app.terminate()
        }
    }

    @MainActor
    func testLargeTextSelectedScopeAndContextStayOnScreen() {
        let app = launch(["--saved-audit-scenario=populated", "--ui-testing-accessibility-xxxl",
                          "--ui-testing-reduce-motion"])
        func select(_ option: XCUIElement, captureName: String) {
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            for _ in 0..<3 where option.frame.midY > app.frame.maxY - 110 {
                app.swipeUp(velocity: .slow)
            }
            if option.frame.midX > app.frame.maxX - 16 {
                let y = option.frame.midY / app.frame.height
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: y))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: y))
                from.press(forDuration: 0.05, thenDragTo: to)
            }
            option.tap()
            XCTAssertTrue(option.isSelected)
            capture(captureName, in: app)
            XCTAssertGreaterThanOrEqual(option.frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(option.frame.maxX, app.frame.maxX)
        }
        XCTAssertTrue(app.buttons["saved.category.menu"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["mugshot.tab.feed"].tap()
        select(app.buttons["Everyone"].firstMatch, captureName: "feed-everyone-large")
        app.buttons["mugshot.tab.add"].tap()
        select(app.buttons["logASipV3.context.elsewhere"], captureName: "add-elsewhere-large")
    }

    @MainActor
    func testLargeTextMemoriesAndCapture() {
        let app = launch([
            "--saved-audit-scenario=populated", "--journal-long-text",
            "--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"
        ])
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        capture("large-text-journal", in: app)
        let open = app.buttons["Open sip"].firstMatch
        for _ in 0..<7 where !open.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(open.isHittable)
        capture("large-text-memory", in: app)
        open.tap()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
        capture("large-text-detail", in: app)
        let screen = app.scrollViews["sip.detail.screen"].firstMatch
        let drink = screen.staticTexts["Iced brown sugar and toasted sesame oat cortado"].firstMatch
        let place = screen.staticTexts["Harborlight Coffee Roasters At the Ferry Building"].firstMatch
        XCTAssertTrue(drink.exists)
        XCTAssertTrue(place.exists)
        XCTAssertLessThanOrEqual(drink.frame.maxY, place.frame.minY)
        XCTAssertLessThanOrEqual(place.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThanOrEqual(screen.buttons["sip.detail.cafe"].frame.height, 44)
        app.swipeUp(velocity: .slow)
        capture("large-text-detail-place", in: app)
        app.buttons["Back"].tap()
        app.buttons["mugshot.tab.add"].tap()
        let missed = app.buttons["logASipV3.photoFallback.missed"]
        XCTAssertTrue(missed.waitForExistence(timeout: 5))
        capture("large-text-add", in: app)
        for _ in 0..<5 where !missed.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(missed.isHittable)
        missed.tap()
        XCTAssertTrue(missed.isSelected)
        let next = app.buttons["logASipV3.primaryAction"]
        for _ in 0..<5 where next.frame.maxY > app.frame.maxY { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(next.isEnabled)
        XCTAssertLessThanOrEqual(next.frame.maxY, app.frame.maxY)
        capture("large-text-disabled", in: app)
    }

    @MainActor
    func testRotationKeepsDraftAndSelection() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The app supports rotation on iPad.")
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch(["--saved-audit-scenario=populated"])
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 5))
        capture("portrait-journal", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].isSelected)
        XCTAssertTrue(app.staticTexts["Honey oat cortado"].isHittable)
        capture("landscape-journal", in: app)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.feed"].waitForExistence(timeout: 5))
        capture("landscape-feed", in: app)
        app.buttons["mugshot.tab.map"].tap()
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        capture("landscape-map", in: app)
        app.buttons["mugshot.tab.saved"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.saved"].waitForExistence(timeout: 5))
        capture("landscape-saved", in: app)
        app.buttons["mugshot.tab.add"].tap()
        let missed = app.buttons["logASipV3.photoFallback.missed"]
        XCTAssertTrue(missed.waitForExistence(timeout: 5))
        missed.tap()
        let entry = app.textFields["logASipV3.drinkName"]
        entry.tap()
        entry.typeText("Cardamom latte")
        app.buttons["Done"].firstMatch.tap()
        capture("landscape-setup", in: app)
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(missed.isSelected)
        XCTAssertEqual(entry.value as? String, "Cardamom latte")
        capture("landscape-right-setup", in: app)
        XCUIDevice.shared.orientation = .portraitUpsideDown
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
        XCTAssertTrue(missed.isSelected)
        XCTAssertEqual(entry.value as? String, "Cardamom latte")
        capture("inverted-setup", in: app)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
        XCTAssertTrue(missed.isSelected)
        XCTAssertEqual(entry.value as? String, "Cardamom latte")
        capture("portrait-setup", in: app)
    }

    @MainActor
    func testLongCaptionExpandsInPlace() {
        let app = launch(["--saved-audit-scenario=populated", "--journal-long-text"])
        app.buttons["mugshot.tab.journal"].tap()
        let more = app.buttons["feed.caption.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        let caption = more.label
        XCTAssertTrue(caption.contains("outside again."))
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        more.tap()
        let expanded = app.staticTexts.matching(NSPredicate(format: "label == %@", caption)).firstMatch
        XCTAssertTrue(expanded.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Back"].exists)
        capture("expanded-note", in: app)
    }

    @MainActor
    func testFailedLibraryDoesNotAnnounceAnEmptyCollection() {
        let app = launch(["--saved-audit-scenario=fatal-error"])
        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        capture("saved-failure", in: app)
        XCTAssertFalse(app.staticTexts["No favorites yet"].exists)
        retry.tap()
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 4))
        XCTAssertFalse(retry.exists)
    }

    @MainActor
    func testMissedPhotoIsAnAccessibleAlternative() {
        let app = launch()
        app.buttons["Add"].tap()
        let missed = app.buttons["logASipV3.photoFallback.missed"]
        XCTAssertTrue(missed.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(missed.frame.height, 44)
        missed.tap()
        XCTAssertTrue(missed.isSelected)
        XCTAssertFalse(app.buttons["logASipV3.primaryAction"].isEnabled)
        missed.tap()
        XCTAssertFalse(missed.isSelected)
    }
}
