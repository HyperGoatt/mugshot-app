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

    // MARK: - Widgets and shortcuts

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
            let action = context == "cafe" ? "logASipV3.photoFallback.missed" : "logASipV3.home.quick"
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

    // MARK: - Friend pins and clusters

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

    // MARK: - Save states and first-post consent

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
            XCTAssertEqual(button.label.contains("Save confirmed"), phase == "finishing")
            XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
            if phase == "repair" {
                XCTAssertTrue(app.buttons["Replace photos"].isHittable)
                XCTAssertTrue(app.buttons["Discard interrupted save"].isHittable)
            }
        }
    }

    @MainActor
    func testFirstPostNoticeNamesThePrivateSaveAndKeepsBack() {
        checkNotice("Private", expectedAction: "Got it · Save privately")
    }

    @MainActor
    func testFriendsNoticeKeepsTheProfileOptOutAndRecoversFromFailure() {
        checkNotice("Friends", expectedAction: "Got it · Publish to Friends")
    }

    @MainActor
    func testEveryoneNoticeExplainsPublicReachAtLargestText() {
        checkNotice("Everyone", expectedAction: "Got it · Publish to Everyone")
    }

    @MainActor
    func testNoticeProtectsAnAcknowledgementInProgress() {
        checkNotice("Saving", expectedAction: "Saving…")
    }

    @MainActor
    private func checkNotice(_ phase: String, expectedAction: String) {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--publish-preview=notice" + phase
        ]
        if phase == "Everyone" { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        let pending = phase == "Saving"
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        let key = "notice-" + phase.lowercased()
        capture(key, in: app)
        let audience = pending ? "Friends" : phase
        let current = app.staticTexts["logASipV3.notice.audience"]
        XCTAssertTrue(current.isHittable)
        XCTAssertEqual(current.label, audience)
        if phase == "Everyone" { XCTAssertGreaterThan(current.frame.height, 40) }
        let privacyText: String
        switch phase {
        case "Private": privacyText = "Only you can see this sip"
        case "Friends": privacyText = "Friends sips stay hidden on your profile"
        case "Everyone": privacyText = "This sip is public"
        default: privacyText = "Closing this notice"
        }
        let identifier = pending ? "pending" : phase == "Friends" ? "optOut" : "explanation"
        let disclosure = app.staticTexts["logASipV3.notice." + identifier]
        var disclosed = disclosure.exists && disclosure.label.contains(privacyText)
        let acknowledge = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@ OR label == %@", "Got it", "Saving…")
        ).firstMatch
        let form = app.collectionViews.firstMatch
        XCTAssertTrue(form.exists)
        let sheetBottom = form.frame.maxY
        for _ in 0..<12 {
            if acknowledge.exists && acknowledge.isHittable && acknowledge.frame.maxY <= sheetBottom { break }
            form.swipeUp()
            disclosed = disclosed || (disclosure.exists && disclosure.label.contains(privacyText))
        }
        capture(key + "-action", in: app)
        XCTAssertLessThanOrEqual(acknowledge.frame.maxY, sheetBottom)
        XCTAssertGreaterThanOrEqual(acknowledge.frame.minY, back.frame.maxY)
        XCTAssertTrue(acknowledge.isHittable)
        XCTAssertEqual(acknowledge.label, expectedAction)
        XCTAssertTrue(disclosed)
        XCTAssertEqual(acknowledge.isEnabled, !pending)
        XCTAssertGreaterThanOrEqual(acknowledge.frame.height, 44)
        XCTAssertGreaterThanOrEqual(back.frame.height, 44)
        XCTAssertEqual(back.label, pending ? "Close" : "Back")
        if phase == "Friends" {
            acknowledge.tap()
            let error = app.staticTexts["Couldn’t confirm your sharing preference. Please try again."]
            XCTAssertTrue(error.waitForExistence(timeout: 3))
            for _ in 0..<3 where !error.isHittable || !acknowledge.isHittable
                || acknowledge.frame.maxY > sheetBottom { form.swipeUp() }
            XCTAssertTrue(error.isHittable)
            XCTAssertLessThanOrEqual(acknowledge.frame.maxY, sheetBottom)
            XCTAssertTrue(acknowledge.isHittable)
            XCTAssertTrue(acknowledge.isEnabled)
            XCTAssertEqual(acknowledge.label, expectedAction)
            capture(key + "-failure", in: app)
        }
        back.tap()
        let choice = app.buttons["logASipV3.visibility.audience." + audience.lowercased()]
        XCTAssertTrue(choice.waitForExistence(timeout: 4))
        XCTAssertTrue(choice.isSelected)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    // MARK: - Additional cafe sips

    @MainActor
    func testAdditionalCafeSipWarnsBeforeSavingAndKeepsTheChoice() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--publish-preview=cafeFollowUp"]
        app.launch()
        let button = app.buttons["logASipV3.primaryAction"]
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        let privateChoice = app.buttons["logASipV3.visibility.audience.private"]
        let explanation = app.staticTexts["logASipV3.audienceExplanation"]
        for _ in 0..<5 where !privateChoice.isHittable || !explanation.isHittable { app.swipeUp() }
        capture("visit-audience", in: app)
        XCTAssertTrue(privateChoice.isSelected)
        XCTAssertTrue(button.isHittable && button.isEnabled)
        XCTAssertTrue(button.label.contains("Add to cafe visit"), button.label)
        XCTAssertTrue(button.label.contains("Everyone"), button.label)
        XCTAssertTrue(button.label.contains("public"), button.label)
        XCTAssertFalse(button.label.contains("Save · Private"))
        XCTAssertTrue(explanation.label.contains("visit’s audience"), explanation.label)
        XCTAssertTrue(explanation.label.contains("Everyone"))
        XCTAssertFalse(explanation.label.contains("Only you"))
        let friends = app.buttons["logASipV3.visibility.audience.friends"]
        if !friends.isHittable { app.swipeDown() }
        friends.tap()
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(button.label.contains("Everyone"), button.label)
        privateChoice.tap()
        XCTAssertTrue(privateChoice.isSelected)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testReconstructedCafeSipNeverTreatsItsSelectionAsTheVisitAudience() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-accessibility-xxxl",
            "--publish-preview=cafeFollowUpRetry"
        ]
        app.launch()
        let action = app.buttons["logASipV3.primaryAction"]
        XCTAssertTrue(action.waitForExistence(timeout: 7))
        for _ in 0..<16 where !action.isHittable { app.swipeUp() }
        capture("visit-audience-unknown", in: app)
        XCTAssertTrue(action.isHittable && action.isEnabled)
        XCTAssertTrue(action.label.contains("Retry"), action.label)
        XCTAssertTrue(action.label.contains("visit’s audience"), action.label)
        XCTAssertTrue(action.label.contains("public"), action.label)
        XCTAssertFalse(action.label.contains("Private"))
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testAdditionalSipNoticeNamesTheCafeVisitBeforeAcknowledgement() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--publish-preview=cafeFollowUpNotice"]
        app.launch()
        let back = app.navigationBars.buttons["Back"]
        XCTAssertTrue(back.waitForExistence(timeout: 7))
        let explanation = app.staticTexts["logASipV3.notice.explanation"]
        capture("notice-visit-audience", in: app)
        let text = explanation.label
        let action = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Got it'")).firstMatch
        let form = app.collectionViews.firstMatch
        for _ in 0..<6 where !action.isHittable || action.frame.maxY > form.frame.maxY { form.swipeUp() }
        capture("notice-visit-action", in: app)
        XCTAssertTrue(text.contains("visit’s audience"), text)
        XCTAssertTrue(text.contains("Everyone"))
        XCTAssertFalse(text.contains("Only you"))
        XCTAssertLessThanOrEqual(action.frame.maxY, form.frame.maxY)
        XCTAssertTrue(action.isHittable)
        XCTAssertEqual(action.label, "Got it · Add to cafe visit")
        back.tap()
        XCTAssertTrue(app.buttons["logASipV3.visibility.audience.private"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    // MARK: - Editing from Review

    @MainActor
    private func reviewPreview(_ phase: String, maximumText: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion", "--publish-preview=" + phase
        ]
        if maximumText { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        XCTAssertTrue(app.staticTexts["Review Mugshot"].firstMatch.waitForExistence(timeout: 7))
        return app
    }

    @MainActor
    private func revealReview(
        _ item: XCUIElement,
        in app: XCUIApplication,
        above footer: XCUIElement? = nil,
        inside scrollView: XCUIElement? = nil
    ) {
        let container: XCUIElement = scrollView ?? app
        let viewport = container.frame
        let top = viewport.minY + (scrollView == nil ? 54 : 16)
        let bottom = min(viewport.maxY - 30, (footer?.frame.minY ?? .infinity) - 12)
        for _ in 0..<28 {
            var distance = viewport.height * 0.31
            if item.exists {
                let rect = item.frame
                let fits = rect.minY >= top && rect.maxY <= bottom
                if fits && item.isHittable { return }
                let delta = rect.midY - (top + bottom) / 2
                distance = min(distance, max(36, abs(delta))) * (delta < 0 ? -1 : 1)
            }
            let start = container.coordinate(
                withNormalizedOffset: CGVector(dx: 0.67, dy: distance < 0 ? 0.33 : 0.67)
            )
            start.press(
                forDuration: 0.05,
                thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                withVelocity: .slow, thenHoldForDuration: 0.1
            )
            // XCTest can silently cancel an alert on the next swipe and
            // make an unintended Rename or Add look like a successful scroll.
            if scrollView != nil, app.alerts.firstMatch.exists {
                capture("unexpected-review-alert", in: app)
                XCTFail("A drag opened an alert")
                return
            }
        }
        XCTFail("Expected the whole control between \(top) and \(bottom). \(item.debugDescription)")
    }

    @MainActor
    func testReviewIdentityCanBeEditedWithTheKeyboardAndReopened() {
        let app = reviewPreview("reviewPeople", maximumText: false)
        let opener = app.buttons["logASipV3.publish.edit.identity"].firstMatch
        let save = app.buttons["logASipV3.primaryAction"].firstMatch
        revealReview(opener, in: app, above: save)
        opener.tap()
        let sheet = app.navigationBars["Edit Mugshot details"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 4))
        let input = app.textFields["Drink name"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        let alternate = app.buttons["Choose a different cafe"].firstMatch
        XCTAssertTrue(alternate.exists)
        XCTAssertGreaterThanOrEqual(alternate.frame.height, 44)
        XCTAssertEqual(input.value as? String, "Maple cortado")
        capture("review-identity", in: app)
        tapEdgeOfReviewInput(input, in: app)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        input.typeText(" with cinnamon")
        let entered = input.value as? String
        XCTAssertTrue(entered?.contains("cinnamon") == true)
        let done = sheet.buttons["Done"]
        XCTAssertTrue(done.isHittable)
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        XCTAssertLessThanOrEqual(input.frame.maxY, keyboard.frame.minY)
        capture("review-identity-keyboard", in: app)
        done.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 4))
        XCTAssertTrue(save.label.contains("Friends"))
        revealReview(opener, in: app, above: save)
        opener.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertEqual(input.value as? String, entered)
        done.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4))
        XCTAssertTrue(save.isEnabled)
    }

    @MainActor
    private func tapEdgeOfReviewInput(_ field: XCUIElement, in app: XCUIApplication) {
        let point = field.frame
        let origin = app.frame.origin
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: point.maxX - origin.x - 14, dy: point.midY - origin.y - 21
        )).tap()
    }

    @MainActor
    func testReviewCanAddAndCancelACustomSipCriterionFromItsEditor() {
        let app = reviewPreview("reviewPeople", maximumText: false)
        let opener = app.buttons["logASipV3.publish.edit.scores"].firstMatch
        let submit = app.buttons["logASipV3.primaryAction"].firstMatch
        revealReview(opener, in: app, above: submit)
        opener.tap()
        let sheet = app.navigationBars["Edit scores & criteria"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        capture("review-editor", in: app)
        let own = app.buttons["logASipV3.publish-sip.suggestion.add-own"].firstMatch
        let suggestions = app.staticTexts["Suggested for this drink"].firstMatch
        XCTAssertTrue(suggestions.waitForExistence(timeout: 4))
        for _ in 0..<4 where !suggestions.isHittable || suggestions.frame.maxY > app.frame.maxY - 60 {
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 1.2))
            start.withOffset(CGVector(dx: 0, dy: 195)).press(forDuration: 0.05, thenDragTo: start)
        }
        XCTAssertTrue(suggestions.isHittable)
        XCTAssertGreaterThanOrEqual(own.frame.minX, sheet.frame.minX)
        XCTAssertLessThanOrEqual(own.frame.maxX, sheet.frame.maxX)
        capture("review-editor-add", in: app)
        XCTAssertTrue(own.isHittable)
        XCTAssertGreaterThanOrEqual(own.frame.height, 44)
        let alert = app.alerts["Add criterion"]
        for confirm in [false, true] {
            own.tap()
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            let add = alert.buttons["Add"]
            XCTAssertFalse(add.isEnabled)
            let field = alert.textFields.firstMatch
            field.tap()
            field.typeText("Maple finish")
            XCTAssertTrue(add.isEnabled)
            if confirm { capture("review-editor-alert", in: app) }
            alert.buttons[confirm ? "Add" : "Cancel"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            XCTAssertTrue(sheet.exists)
            if !confirm { capture("review-editor-cancel", in: app) }
            let rename = app.buttons["Rename Maple finish"]
            if confirm {
                XCTAssertTrue(rename.waitForExistence(timeout: 4))
            } else {
                XCTAssertFalse(rename.exists)
            }
        }
        let done = sheet.buttons["Done"]
        done.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4))
        XCTAssertTrue(submit.label.contains("Friends"))
        revealReview(opener, in: app, above: submit)
        opener.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let rename = app.buttons["Rename Maple finish"].firstMatch
        XCTAssertTrue(rename.exists)
        let content = app.scrollViews.containing(.button, identifier: own.identifier).firstMatch
        revealReview(rename, in: app, inside: content)
        rename.tap()
        let renaming = app.alerts["Rename criterion"]
        XCTAssertTrue(renaming.waitForExistence(timeout: 5))
        XCTAssertEqual(renaming.textFields.firstMatch.value as? String, "Maple finish")
        renaming.buttons["Cancel"].tap()
        XCTAssertTrue(renaming.waitForNonExistence(timeout: 4))
        XCTAssertTrue(rename.exists)
        XCTAssertTrue(app.buttons["Rename Silky milk and maple sweetness"].exists)
        XCTAssertTrue(app.buttons["Rename Quiet seats by the window"].exists)
        done.tap()
    }

    @MainActor
    func testLargestReviewEditorKeepsTheCustomCafeRatingSeparate() {
        let app = reviewPreview("reviewPeople")
        let edit = app.buttons["logASipV3.publish.edit.scores"].firstMatch
        let publish = app.buttons["logASipV3.primaryAction"].firstMatch
        let sheet = app.navigationBars["Edit scores & criteria"]
        let done = sheet.buttons["Done"]
        let add = "logASipV3.publish-context.suggestion.add-own"
        let scroll = app.scrollViews.containing(.button, identifier: add).firstMatch
        let cafe = "logASipV3.publish-context.criterion.quiet-corner"
        let remove = app.buttons[cafe + ".remove"].firstMatch
        let rating = app.descendants(matching: .any)[cafe + ".rating"].firstMatch
        let sip = app.descendants(matching: .any)["logASipV3.publish-sip.criterion.silky-milk-and-maple-sweetness.rating"]
        for opening in 1...2 {
            revealReview(edit, in: app, above: publish)
            edit.tap()
            XCTAssertTrue(sheet.waitForExistence(timeout: 4))
            XCTAssertTrue(scroll.waitForExistence(timeout: 4))
            XCTAssertGreaterThanOrEqual(done.frame.height, 44)
            XCTAssertEqual(sip.value as? String, "4.0 out of 5")
            if opening == 1 {
                let own = app.buttons[add].firstMatch
                revealReview(own, in: app, inside: scroll)
                XCTAssertGreaterThanOrEqual(own.frame.height, 44)
                capture("review-cafe-add-ax", in: app)
                own.tap()
                let alert = app.alerts["Add criterion"]
                XCTAssertTrue(alert.waitForExistence(timeout: 4))
                alert.textFields.firstMatch.tap()
                alert.textFields.firstMatch.typeText("Quiet corner")
                alert.buttons["Add"].tap()
                XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
                XCTAssertTrue(sheet.exists)
                XCTAssertTrue(rating.waitForExistence(timeout: 4))
                revealReview(rating, in: app, inside: scroll)
                XCTAssertGreaterThanOrEqual(rating.frame.height, 44)
                rating.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                revealReview(remove, in: app, inside: scroll)
                XCTAssertGreaterThanOrEqual(remove.frame.width, 44)
                XCTAssertGreaterThanOrEqual(remove.frame.height, 44)
                remove.tap()
                let undo = app.alerts["Remove Quiet corner?"]
                XCTAssertTrue(undo.waitForExistence(timeout: 4))
                undo.buttons["Keep it"].tap()
                XCTAssertTrue(undo.waitForNonExistence(timeout: 4))
            } else {
                revealReview(rating, in: app, inside: scroll)
                capture("review-cafe-score-ax", in: app)
            }
            XCTAssertEqual(rating.value as? String, "5.0 out of 5")
            XCTAssertEqual(sip.value as? String, "4.0 out of 5")
            XCTAssertTrue(done.isHittable)
            done.tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 4))
            XCTAssertTrue(publish.isEnabled && publish.label.contains("Friends"))
        }
    }

    // MARK: - Tagged friends

    @MainActor
    func testReviewTagsAndCriteriaFollowAccessibilityText() {
        let app = reviewPreview("reviewPeople")
        let people = app.buttons["Choose people to tag"]
        revealReview(people, in: app)
        let title = app.staticTexts["Tag people"].firstMatch
        let tagHeight = title.frame.height
        capture("review-people-ax", in: app)
        XCTAssertGreaterThanOrEqual(people.frame.width, 44)
        XCTAssertGreaterThanOrEqual(people.frame.height, 44)
        let details = app.buttons["See what shaped this"]
        revealReview(details, in: app)
        capture("review-score-ax", in: app)
        let detailHeight = details.frame.height
        details.tap()
        let component = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Silky milk and maple sweetness")
        ).firstMatch
        let setting = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Quiet seats by the window")
        ).firstMatch
        XCTAssertTrue(component.waitForExistence(timeout: 4))
        revealReview(component, in: app)
        capture("review-expanded-ax", in: app)
        let componentHeight = component.frame.height
        revealReview(setting, in: app)
        XCTAssertTrue(setting.isHittable)
        XCTAssertGreaterThan(tagHeight, 44)
        XCTAssertGreaterThan(detailHeight, 44)
        XCTAssertGreaterThan(componentHeight, 40)
        XCTAssertLessThanOrEqual(setting.frame.maxX, app.frame.maxX)
        XCTAssertTrue(app.buttons["logASipV3.primaryAction"].isEnabled)
    }

    @MainActor
    func testReviewWithFourTagsLeavesAFullSizeEditAction() {
        let app = reviewPreview("reviewPeople", maximumText: false)
        let tag = app.buttons["Choose people to tag"]
        for _ in 0..<6 where !tag.isHittable { app.swipeUp() }
        capture("review-people", in: app)
        XCTAssertTrue(tag.isHittable)
        XCTAssertGreaterThanOrEqual(tag.frame.width, 44)
        XCTAssertGreaterThanOrEqual(tag.frame.height, 44)
        let name = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Hal")
        ).firstMatch
        XCTAssertTrue(name.exists)
        if name.frame.intersects(tag.frame) { XCTFail("The last tagged person overlaps the action.") }
        XCTAssertGreaterThanOrEqual(app.staticTexts["Tag people"].firstMatch.frame.width, 76)
    }

    @MainActor
    func testFailedAccountSearchNeverClaimsAnEmptyResult() {
        let app = reviewPreview("reviewPeople", maximumText: false)
        let tag = app.buttons["Choose people to tag"]
        for _ in 0..<6 where !tag.isHittable { app.swipeUp() }
        tag.tap()
        let input = app.textFields["Search Mugshot accounts"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("june")
        let error = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "couldn’t search accounts")
        ).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 6))
        capture("review-tag-failure", in: app)
        let noMatches = app.staticTexts["No Mugshot accounts match that search."].exists
        let canRead = error.isHittable
        input.typeText("1")
        XCTAssertTrue(error.waitForExistence(timeout: 6))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(tag.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["4 tagged"].exists)
        XCTAssertFalse(noMatches)
        XCTAssertTrue(canRead)
    }

    @MainActor
    func testTagPickerKeepsCancelAndAppliesDoneAtLargestText() {
        let app = reviewPreview("reviewPeople")
        let tag = app.buttons["Choose people to tag"]
        revealReview(tag, in: app)
        var height: CGFloat = 0
        for commit in [false, true] {
            tag.tap()
            let june = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "June")).firstMatch
            XCTAssertTrue(june.waitForExistence(timeout: 6))
            revealReview(june, in: app)
            XCTAssertTrue(june.isSelected)
            height = june.frame.height
            capture("review-tags-selected-ax", in: app)
            june.tap()
            let close = app.navigationBars.buttons[commit ? "Done" : "Cancel"]
            XCTAssertTrue(close.isHittable)
            XCTAssertGreaterThanOrEqual(close.frame.height, 44)
            close.tap()
            XCTAssertTrue(tag.waitForExistence(timeout: 5))
            let count = commit ? "3 tagged" : "4 tagged"
            XCTAssertTrue(app.staticTexts[count].waitForExistence(timeout: 4))
            XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
            if !commit { revealReview(tag, in: app) }
        }
        capture("review-tags-edited-ax", in: app)
        XCTAssertGreaterThan(height, 85)
    }

    // MARK: - Home recipes and attachment permissions

    @MainActor
    private func tapRecipeSwitch(_ element: XCUIElement) {
        let control = element.switches.firstMatch
        let target = control.exists ? control : element
        XCTAssertTrue(target.isHittable, target.debugDescription)
        target.tap()
    }

    @MainActor
    func testReviewRecipeRightsExplainAndRevokePublicReuse() {
        let app = reviewPreview("reviewRecipe")
        let title = app.staticTexts["Recipe source and rights"].firstMatch
        let submit = app.buttons["logASipV3.primaryAction"]
        revealReview(title, in: app)
        let headingHeight = title.frame.height
        let source = app.buttons["logASipV3.recipe.source"]
        revealReview(source, in: app)
        XCTAssertGreaterThanOrEqual(source.frame.height, 44)
        capture("review-source-ax", in: app)
        let allow = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Allow save and adapt")).firstMatch
        revealReview(allow, in: app)
        capture("review-rights-ax", in: app)
        XCTAssertFalse(submit.isEnabled)
        XCTAssertTrue(allow.isEnabled)
        tapRecipeSwitch(allow)
        let reuse = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "I understand")).firstMatch
        XCTAssertTrue(reuse.waitForExistence(timeout: 4))
        revealReview(reuse, in: app)
        XCTAssertFalse(submit.isEnabled)
        capture("review-acknowledge-ax", in: app)
        tapRecipeSwitch(reuse)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(submit.label.contains("Recipe · Everyone"), submit.label)
        XCTAssertTrue(submit.label.contains("Publish · Friends"), submit.label)
        revealReview(allow, in: app)
        tapRecipeSwitch(allow)
        XCTAssertFalse(submit.isEnabled)
        XCTAssertFalse(reuse.exists)
        revealReview(allow, in: app)
        tapRecipeSwitch(allow)
        XCTAssertTrue(reuse.waitForExistence(timeout: 4))
        XCTAssertFalse(submit.isEnabled)
        XCTAssertGreaterThan(headingHeight, 44)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testRecipeSourceAndAudienceStaySeparateFromTheSip() {
        let app = reviewPreview("reviewRecipe", maximumText: false)
        let recipe = app.otherElements["logASipV3.recipe.audienceControls"]
        let sip = app.buttons["logASipV3.visibility.audience.friends"]
        let submit = app.buttons["logASipV3.primaryAction"]
        let source = app.buttons["logASipV3.recipe.source"]
        XCTAssertTrue(recipe.exists && sip.isSelected)
        XCTAssertTrue(recipe.buttons["Everyone"].isSelected)
        revealReview(source, in: app, above: submit)
        XCTAssertTrue(source.isHittable)
        XCTAssertEqual(source.value as? String, "My original recipe")
        source.tap()
        let purchased = app.buttons["Purchased recipe"].firstMatch
        XCTAssertTrue(purchased.waitForExistence(timeout: 5))
        capture("review-choose-source", in: app)
        purchased.tap()
        XCTAssertTrue(purchased.waitForNonExistence(timeout: 4))
        XCTAssertEqual(source.value as? String, "Purchased recipe")
        XCTAssertFalse(submit.isEnabled)
        let personal = recipe.buttons["Private"]
        revealReview(personal, in: app, above: submit)
        XCTAssertTrue(personal.isHittable)
        personal.tap()
        XCTAssertTrue(personal.isSelected)
        XCTAssertTrue(sip.isSelected)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(submit.label.contains("Recipe · Private"), submit.label)
        XCTAssertTrue(submit.label.contains("Publish · Friends"), submit.label)
        capture("review-private-recipe", in: app)
        revealReview(recipe.buttons["Everyone"], in: app, above: submit)
        recipe.buttons["Everyone"].tap()
        XCTAssertFalse(submit.isEnabled)
        XCTAssertTrue(sip.isSelected)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testApprovedInstructionsHaveTheirOwnAudienceOnReview() {
        let app = reviewPreview("reviewAttached", maximumText: false)
        let publish = app.buttons["logASipV3.primaryAction"].firstMatch
        let recipe = app.otherElements["logASipV3.recipe.audienceControls"]
        let sipFriends = app.buttons["logASipV3.visibility.audience.friends"]
        let approved = app.staticTexts["logASipV3.approvedInstructions"].firstMatch
        let personal = recipe.buttons["Private"]
        revealReview(personal, in: app, above: publish)
        capture("home-approved", in: app)
        XCTAssertTrue(personal.isSelected)
        XCTAssertTrue(publish.isEnabled)
        XCTAssertTrue(publish.label.contains("Publish · Everyone"))
        XCTAssertTrue(publish.label.contains("Post recipe · Private"), publish.label)
        XCTAssertTrue(publish.label.contains("Instructions · Everyone"), publish.label)
        XCTAssertTrue(approved.waitForExistence(timeout: 4))
        XCTAssertTrue(approved.label.contains("Everyone"))
        XCTAssertTrue(approved.label.contains("save and adapt"))
        let friends = recipe.buttons["Friends"]
        revealReview(friends, in: app, above: publish)
        friends.tap()
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(publish.label.contains("Post recipe · Friends"), publish.label)
        XCTAssertTrue(publish.label.contains("Instructions · Everyone"), publish.label)
        let attachment = app.staticTexts["Recipe attachment"].firstMatch
        let components = app.staticTexts["Linked component instructions are never shared automatically."].firstMatch
        revealReview(components, in: app, above: publish)
        XCTAssertTrue(attachment.isHittable)
        capture("home-full-details", in: app)
        revealReview(sipFriends, in: app, above: publish)
        sipFriends.tap()
        XCTAssertTrue(sipFriends.isSelected)
        XCTAssertTrue(approved.waitForNonExistence(timeout: 4))
        XCTAssertFalse(publish.label.contains("Instructions ·"))
        XCTAssertFalse(publish.label.contains("Post recipe ·"))
        XCTAssertTrue(publish.label.contains("Publish · Friends"))
        let nameOnly = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Only the recipe name"
        )).firstMatch
        revealReview(nameOnly, in: app, above: publish)
        capture("home-name-only", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testFriendsInstructionsExplainExistingPublicAccessAtLargestText() {
        let app = reviewPreview("reviewAttachedFriends")
        let submit = app.buttons["logASipV3.primaryAction"].firstMatch
        let approved = app.staticTexts["logASipV3.approvedInstructions"].firstMatch
        XCTAssertTrue(approved.waitForExistence(timeout: 4))
        for _ in 0..<12 where approved.frame.minY > app.frame.height { app.swipeUp() }
        revealReview(approved, in: app)
        capture("home-friends-ax", in: app)
        XCTAssertTrue(approved.label.contains("Friends"))
        XCTAssertTrue(approved.label.contains("public"))
        XCTAssertLessThanOrEqual(approved.frame.maxX, app.frame.maxX)

        for _ in 0..<12 where submit.frame.maxY > app.frame.maxY { app.swipeUp() }
        revealReview(submit, in: app)
        capture("home-friends-footer-ax", in: app)
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(submit.label.contains("Post recipe · Private"), submit.label)
        XCTAssertTrue(submit.label.contains("Instructions · Friends or wider"), submit.label)
        XCTAssertLessThan(submit.frame.height, app.frame.height * 0.4)
        XCTAssertGreaterThanOrEqual(submit.frame.height, 44)

        let notice = app.staticTexts["logASipV3.notice.audience"].firstMatch
        let start = submit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        let distance = min(submit.frame.height * 0.75, 116)
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
            withVelocity: .slow, thenHoldForDuration: 0.1
        )
        XCTAssertFalse(notice.exists, "A scroll must never start a submission")
        revealReview(submit, in: app)
        submit.tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 4))
        XCTAssertEqual(notice.label, "Friends")
        let reminder = app.staticTexts["logASipV3.notice.instructions"].firstMatch
        let form = app.collectionViews.firstMatch
        for _ in 0..<12 where !reminder.exists { form.swipeUp() }
        revealReview(reminder, in: app, inside: form)
        XCTAssertGreaterThanOrEqual(reminder.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        XCTAssertLessThanOrEqual(reminder.frame.maxY, form.frame.maxY)
        XCTAssertTrue(reminder.label.contains("public"))
        capture("home-friends-notice-ax", in: app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 4))
        XCTAssertTrue(submit.label.contains("Instructions · Friends or wider"))
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testRecoveredInstructionsKeepTheirApprovedAudienceWithoutThePicker() {
        let app = reviewPreview("reviewAttachedRetry", maximumText: false)
        let retry = app.buttons["logASipV3.primaryAction"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 4))
        capture("home-instructions-retry", in: app)
        XCTAssertTrue(retry.isEnabled)
        XCTAssertTrue(retry.label.contains("Retry · Everyone"), retry.label)
        XCTAssertTrue(retry.label.contains("Instructions · Everyone"), retry.label)
        XCTAssertFalse(app.buttons["logASipV3.visibility.audience.friends"].isEnabled)
        XCTAssertFalse(app.staticTexts["Recipe attachment"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testReviewPurchasedRecipeExplainsWhyEveryoneIsUnavailable() {
        let app = reviewPreview("reviewPurchased")
        let restriction = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Purchased and external instructions")
        ).firstMatch
        revealReview(restriction, in: app)
        capture("review-purchased-ax", in: app)
        let allow = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Allow save and adapt")).firstMatch
        XCTAssertTrue(allow.exists)
        XCTAssertFalse(allow.isEnabled)
        XCTAssertFalse(app.buttons["logASipV3.primaryAction"].isEnabled)
        XCTAssertGreaterThan(restriction.frame.height, 90)
    }

    // MARK: - Receipts and recovery

    @MainActor
    func testPrivateReceiptNeverSuggestsTheSipIsPublic() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--publish-preview=finishingPrivate"]
        app.launch()
        let button = app.buttons["logASipV3.primaryAction"]
        XCTAssertTrue(button.waitForExistence(timeout: 6))
        capture("publish-finishing-private", in: app)
        XCTAssertFalse(button.isEnabled)
        XCTAssertTrue(button.label.contains("Saved privately"), button.label)
        XCTAssertFalse(button.label.contains("posted"))
        let title = app.staticTexts["mugshot.screen.title.publish mugshot"]
        XCTAssertTrue(title.exists)
        XCTAssertEqual(title.label, "Review Mugshot")
        XCTAssertTrue(app.buttons["logASipV3.visibility.audience.private"].isSelected)
        XCTAssertFalse(app.descendants(matching: .any)["logASipV3.shareHub"].exists)
    }

    @MainActor
    func testMixedRecoveryShowsEachResultBeforeRetry() {
        checkRecoverySummary("mixed")
    }

    @MainActor
    func testPausedRecoveryNeverCountsAnUncheckedSipAsConfirmed() {
        checkRecoverySummary("partial")
    }

    @MainActor
    private func checkRecoverySummary(_ phase: String) {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-recovery-banner-design-qa",
            "--recovery-preview=" + phase
        ]
        app.launch()
        let banner = app.otherElements["automaticSipRecoveryBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 6))
        capture("recovery-" + phase, in: app)
        let counted = app.staticTexts["2 saves need attention"].exists
        let canRetry = app.buttons["Retry"].exists && app.buttons["Retry"].isHittable
        let claimsComplete = app.staticTexts["Mugshot is already posted"].exists
            || app.staticTexts["Save confirmed"].exists
        app.buttons["Review"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        capture("review-" + phase, in: app)
        let missing = phase == "mixed" ? "Saved photo missing" : "1 sip still needs a check."
        XCTAssertTrue(app.staticTexts[missing].exists)
        let published = app.staticTexts["Server save confirmed"].firstMatch
        let retry = app.buttons["Retry eligible saves"]
        var sawConfirmation = published.exists
        for _ in 0..<6 where !retry.exists || !retry.isHittable {
            app.swipeUp()
            sawConfirmation = sawConfirmation || published.exists
        }
        capture("review-" + phase + "-actions", in: app)
        XCTAssertTrue(sawConfirmation)
        XCTAssertTrue(retry.isHittable)
        XCTAssertFalse(app.buttons["Finish eligible saves"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 3))
        XCTAssertTrue(counted && canRetry && !claimsComplete)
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
            XCTAssertFalse(app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "saved sip")
            ).firstMatch.exists)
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
                XCTAssertFalse(app.staticTexts["Server save confirmed"].exists)
                app.buttons["Done"].tap()
            }
        }
    }

    // MARK: - Feed, photos and detail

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
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Flat white at ")).firstMatch
        for _ in 0..<5 where !open.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(open.isHittable)
        open.tap()
        let back = app.buttons["Back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        capture("feed-pushed", in: app)
        tapInsideToolbarEdge(back)
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
    }

    // MARK: - Local and posted sip edits

    @MainActor
    private func editLocalSip(in app: XCUIApplication) {
        let actions = app.buttons["Sip actions"].firstMatch
        XCTAssertTrue(actions.waitForExistence(timeout: 6))
        tapInsideToolbarEdge(actions)
        let edit = app.buttons["Edit Sip"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Delete Sip"].firstMatch.exists)
        edit.tap()
        XCTAssertTrue(app.navigationBars["Edit sip"].waitForExistence(timeout: 6))
    }

    @MainActor
    private func openLocalEditor(large: Bool = false) -> XCUIApplication {
        var args = ["--saved-audit-scenario=populated", "--ui-testing-reduce-motion"]
        if large { args.append("--ui-testing-accessibility-xxxl") }
        let app = launch(args)
        app.buttons["mugshot.tab.feed"].tap()
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Flat white at ")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        XCTAssertTrue(open.isHittable)
        XCTAssertLessThanOrEqual(open.frame.midY, app.buttons["mugshot.tab.journal"].frame.minY)
        open.tap()
        editLocalSip(in: app)
        return app
    }

    @MainActor
    func testLocalSipEditorExplainsRequiredCaptionAndCancelsChanges() {
        let app = openLocalEditor()
        let bar = app.navigationBars["Edit sip"]
        let save = bar.buttons["Save"]
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(app.staticTexts["Edits stay on this device. Shared posts won’t change."].firstMatch.isHittable)
        capture("local-edit", in: app)
        let message = app.staticTexts["Add a caption before saving."].firstMatch
        XCTAssertTrue(message.exists)
        let caption = app.textFields["localEdit.caption"].firstMatch
        XCTAssertTrue(caption.isHittable)
        // Include the inset just inside the visible trailing edge.
        caption.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: 7, dy: 0)).tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 3))
        caption.typeText("Rain on the awning")
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(message.exists)
        checkEditorField(caption, in: app, captureName: "local-edit-keyboard")
        let onlyMe = app.buttons["localEdit.audience.private"].firstMatch
        for _ in 0..<5 where !onlyMe.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["localEdit.audience.friends"].firstMatch.isSelected)
        onlyMe.tap()
        let hint = app.staticTexts["Only you can see this sip in Mugshot."].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 4))
        capture("local-edit-audience", in: app)
        tapInsideToolbarEdge(bar.buttons["Cancel"])
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        editLocalSip(in: app)
        XCTAssertTrue(app.buttons["localEdit.audience.friends"].firstMatch.isSelected)
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(message.exists)
        XCTAssertFalse((caption.value as? String)?.contains("awning") == true)
        bar.buttons["Cancel"].tap()
    }

    @MainActor
    func testLocalSipEditorKeepsThePrivateNoteSeparate() {
        let app = openLocalEditor()
        let bar = app.navigationBars["Edit sip"]
        let caption = app.textFields["localEdit.caption"].firstMatch
        let note = app.textFields["localEdit.privateNote"].firstMatch
        caption.tap()
        caption.typeText("Coffee before the ferry")
        app.buttons["Done"].firstMatch.tap()
        for _ in 0..<4 where !note.isHittable { app.swipeUp(velocity: .slow) }
        note.tap()
        note.typeText("Remember the corner table")
        checkEditorField(note, in: app, captureName: "local-note-keyboard")
        let save = bar.buttons["Save"]
        XCTAssertTrue(save.isEnabled)
        tapInsideToolbarEdge(save)
        XCTAssertTrue(bar.waitForNonExistence(timeout: 6))
        editLocalSip(in: app)
        XCTAssertEqual(caption.value as? String, "Coffee before the ferry")
        XCTAssertEqual(note.value as? String, "Remember the corner table")
        XCTAssertTrue(app.buttons["localEdit.audience.friends"].firstMatch.isSelected)
        capture("local-edit-reopened", in: app)
        bar.buttons["Cancel"].tap()
    }

    @MainActor
    func testLocalSipEditorAtLargestText() throws {
        let app = openLocalEditor(large: true)
        let bar = app.navigationBars["Edit sip"]
        XCTAssertFalse(bar.buttons["Save"].isEnabled)
        capture("local-edit-large", in: app)
        // A presented sheet can silently lose the parent fixture's type
        // setting. The standard three-line body field is only 61–65 pt.
        let caption = app.textFields["localEdit.caption"].firstMatch
        XCTAssertGreaterThan(caption.frame.height, 120)
        let save = app.buttons["Save sip"].firstMatch
        for _ in 0..<10 where !save.exists || save.frame.maxY > app.frame.maxY {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(save.exists)
        XCTAssertFalse(save.isEnabled)
        XCTAssertGreaterThanOrEqual(save.frame.minY, bar.frame.maxY)
        XCTAssertLessThanOrEqual(save.frame.maxY, app.frame.maxY + 1)
        capture("local-edit-large-save", in: app)
        try app.performAccessibilityAudit(for: [.textClipped, .hitRegion])
        tapInsideToolbarEdge(bar.buttons["Cancel"])
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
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
    private func checkEditorField(_ field: XCUIElement, in app: XCUIApplication, captureName: String) {
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        capture(captureName, in: app)
        // Include the 14 pt inset between the text field and its border.
        XCTAssertLessThanOrEqual(field.frame.maxY + 14, done.frame.minY + 0.5)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func testPostEditKeepsCaptionAboveKeyboard() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-edit-sip-design-qa"]
        app.launch()
        let caption = app.textFields["editSip.caption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 6))
        // Include the inset just inside the visible trailing edge.
        caption.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: 7, dy: 0)).tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 3))
        caption.typeText(" Ferry")
        checkEditorField(caption, in: app, captureName: "post-edit-keyboard")
        XCTAssertTrue((caption.value as? String)?.contains("Ferry") == true)
        XCTAssertTrue(app.navigationBars["Edit Sip"].buttons["Cancel"].isHittable)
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
        tapInsideToolbarEdge(top.buttons["Save"])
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

    // MARK: - Conversations and tab navigation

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
        app.buttons["Minimize comment"].tap()
        XCTAssertTrue(post.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Edit sip"].isHittable)
        let reopen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Comment,")).firstMatch
        XCTAssertTrue(reopen.isHittable)
        reopen.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 4))
        XCTAssertEqual(input.value as? String, "Save me a seat")
        XCTAssertTrue(post.isEnabled)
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
        XCTAssertEqual(app.buttons.matching(identifier: "journal.sip.00000000-0000-4000-8010-000000000201").count, 1)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.feed"].waitForExistence(timeout: 5))
        capture("tab-return", in: app)
        XCTAssertFalse(app.staticTexts["Recent sips"].exists)
        XCTAssertFalse(app.staticTexts["mugshot.screen.title.saved"].exists)
        // The first memory is Private. Your Mix omits it and shows the
        // Friends entry from the same Journal exactly once.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Honey oat cortado at ")).firstMatch.exists)
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Flat white at "))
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
        XCTAssertTrue(app.staticTexts["What are you making?"].waitForExistence(timeout: 4))
        capture("home", in: app)
        app.buttons["logASipV3.home.quick"].tap()
        XCTAssertTrue(app.textFields["logASipV3.drinkName"].waitForExistence(timeout: 4))
        capture("home-quick", in: app)
    }

    // MARK: - Journal, capture and adaptive layouts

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
            let card = app.buttons["journal.sip.00000000-0000-4000-8010-000000000201"]
            XCTAssertTrue(card.waitForExistence(timeout: 4))
            XCTAssertTrue(card.label.contains(drink))
            XCTAssertTrue(card.label.contains("Harborlight Coffee Roasters"))
            XCTAssertGreaterThanOrEqual(card.frame.height, 84)
            if name == "photo" || name == "missing-file" {
                let state = name == "photo" ? "Photo" : "Photo unavailable"
                let ready = NSPredicate(format: "label CONTAINS %@", state)
                let loaded = XCTNSPredicateExpectation(predicate: ready, object: card)
                XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 4), .completed)
                XCTAssertFalse(card.label.contains("Warning"))
                XCTAssertFalse(card.label.contains("No sip photo"))
                XCTAssertEqual(card.frame.height, 84, accuracy: 2)
                XCTAssertLessThanOrEqual(card.frame.maxX, app.frame.maxX)
            }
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
        let open = app.buttons["journal.sip.00000000-0000-4000-8010-000000000201"]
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
        XCTAssertTrue(app.buttons["journal.sip.00000000-0000-4000-8010-000000000201"].isHittable)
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
    func testLongCaptionOpensInFullFromCompactJournalRow() {
        let app = launch(["--saved-audit-scenario=populated", "--journal-long-text"])
        app.buttons["mugshot.tab.journal"].tap()
        let card = app.buttons["journal.sip.00000000-0000-4000-8010-000000000201"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertFalse(card.label.contains("outside again."))
        XCTAssertGreaterThanOrEqual(card.frame.height, 44)
        card.tap()
        let fullCaption = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label ENDSWITH %@", "We took the long way", "outside again."
        )).firstMatch
        XCTAssertTrue(fullCaption.waitForExistence(timeout: 4))
        capture("journal-full-caption", in: app)
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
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
