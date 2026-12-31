import XCTest

final class testMugshotUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func journalCards(_ container: XCUIElement, containing text: String) -> XCUIElementQuery {
        container.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'journal.sip.' AND label CONTAINS %@", text)
        )
    }

    @MainActor
    func testPublishedRecoveryBannerIsTruthfulAndDismissible() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-recovery-banner-design-qa"
        ]
        app.launch()

        let banner = app.otherElements["automaticSipRecoveryBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        attachScreenshot(named: "single-recovery")
        XCTAssertTrue(app.staticTexts["Save confirmed"].exists)
        XCTAssertFalse(app.staticTexts["Mugshot is already posted"].exists)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "already saved")
        ).firstMatch.exists)
        XCTAssertTrue(app.buttons["Finish"].exists)
        XCTAssertTrue(app.buttons["Review"].exists)
        XCTAssertFalse(app.buttons["Retry"].exists)
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "online")
        ).firstMatch.exists)
        for id in ["Finish", "Review", "automaticSipRecoveryBanner.dismiss"] {
            XCTAssertGreaterThanOrEqual(app.buttons[id].frame.height, 44)
            XCTAssertGreaterThanOrEqual(app.buttons[id].frame.width, 44)
        }
        attachScreenshot(named: "04 After - Published recovery")

        app.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["Save recovery"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Server save confirmed"].exists)
        attachScreenshot(named: "recovery-review")
        XCTAssertTrue(app.staticTexts["6b50780a-0fd1-4182-93ea-8a33befea2ff"].exists)
        app.buttons["Done"].tap()

        app.buttons["automaticSipRecoveryBanner.dismiss"].tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 1))
    }

    @MainActor
    func testEditorialPourDisclosuresAndSafeVisitContext() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing",
            "--ui-testing-reset",
            "--ui-testing-sip-detail-design-qa"
        ]
        app.launch()

        XCTAssertTrue(app.scrollViews["sip.detail.screen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Oops, missed the photo"].exists)
        let journal = app.buttons["sip.detail.journal.toggle"]
        XCTAssertTrue(journal.waitForExistence(timeout: 3))
        XCTAssertEqual(journal.label, "Your journal, Friends")
        XCTAssertEqual(journal.value as? String, "Expanded")
        let sip = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Starts with a punchy")).firstMatch
        let cafe = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "This was a to-go")).firstMatch
        XCTAssertTrue(sip.exists)
        XCTAssertTrue(cafe.exists)
        tapAfterRevealing(sip, in: app)
        XCTAssertTrue(cafe.waitForNonExistence(timeout: 2))
        XCTAssertEqual(journal.value as? String, "Collapsed")
        tapAfterRevealing(journal, in: app)
        XCTAssertTrue(cafe.waitForExistence(timeout: 2))
        XCTAssertEqual(journal.value as? String, "Expanded")

        // The receipt scrolls beneath the glass dock. A partly obscured
        // button can report isHittable even when its center is behind Edit.
        let dock = app.buttons["Edit sip"]
        XCTAssertTrue(dock.isHittable)
        let taste = app.buttons["sip.detail.taste.toggle"]
        XCTAssertTrue(taste.waitForExistence(timeout: 3))
        XCTAssertEqual(taste.value as? String, "Collapsed")
        tapAfterRevealing(taste, in: app, above: dock)
        XCTAssertEqual(taste.value as? String, "Expanded")
        taste.tap()

        let sipRatings = app.buttons["sip.detail.rating.sip"]
        let cafeRatings = app.buttons["sip.detail.rating.cafe"]
        tapAfterRevealing(sipRatings, in: app, above: dock)
        XCTAssertEqual(sipRatings.value as? String, "Expanded")
        XCTAssertEqual(cafeRatings.value as? String, "Collapsed")
        tapAfterRevealing(cafeRatings, in: app, above: dock)
        XCTAssertEqual(cafeRatings.value as? String, "Expanded")
        XCTAssertEqual(sipRatings.value as? String, "Expanded")

        XCTAssertFalse(app.buttons["sip.detail.visitContext.toggle"].exists)
        XCTAssertFalse(app.staticTexts["11 Cannon St"].exists)
        attachScreenshot(named: "07 After - Connected detail actions")
    }

    @MainActor
    func testSignedOutShellKeepsDiscoveryOpenAndRequestsAuthAfterGuestDraft() throws {
        let app = launch(reset: true, extraArguments: [
            "--ui-testing-signed-out", "--saved-audit-scenario=populated", "--ui-testing-reduce-motion"
        ])
        let close = app.buttons["Keep exploring"]
        let saved = app.buttons["mugshot.tab.saved"]
        // This fixture opens Saved with a real guest owner and a local cafe.
        XCTAssertTrue(saved.isSelected)
        app.buttons["mugshot.tab.map"].tap()
        XCTAssertTrue(app.buttons["mugshot.tab.map"].isSelected)
        XCTAssertTrue(app.textFields["map.search.query"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["Friends make discovery better"].waitForExistence(timeout: 4))
        XCTAssertTrue(close.isHittable)
        attachScreenshot(named: "guest-feed-gate")
        close.tap()
        saved.tap()
        XCTAssertTrue(saved.isSelected)
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Your journal lives here"].waitForExistence(timeout: 4))
        close.tap()
        XCTAssertTrue(saved.isSelected)

        let log = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "saved.cafe.logSip.")
        ).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 4))
        tapAfterRevealing(log, in: app)
        let missed = v3Element("logASipV3.photoFallback.missed", in: app)
        XCTAssertTrue(missed.waitForExistence(timeout: 4))
        missed.tap()
        let drink = v3Element("logASipV3.drinkName", in: app)
        tapAfterRevealing(drink, in: app)
        drink.typeText("Guest cortado")
        tapV3PrimaryAction(in: app)
        for score in ["sipScore", "contextScore"] {
            tapAfterRevealing(v3Element("logASipV3.\(score)", in: app), in: app)
            tapV3PrimaryAction(in: app)
        }

        let caption = v3Element("logASipV3.caption", in: app)
        tapAfterRevealing(caption, in: app)
        caption.typeText("Guest memory")
        dismissKeyboard(in: app)
        let onlyMe = app.buttons["logASipV3.visibility.audience.private"]
        XCTAssertTrue(onlyMe.isSelected, "A new guest starts with a private Cafe sip.")
        tapAfterRevealing(onlyMe, in: app)
        XCTAssertTrue(onlyMe.isSelected)
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Save this draft to your journal"].waitForExistence(timeout: 4))
        let preserved = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Nothing publishes until you return"
        )).firstMatch
        XCTAssertTrue(preserved.exists)
        attachScreenshot(named: "guest-draft-gate")
        close.tap()
        XCTAssertTrue(onlyMe.waitForExistence(timeout: 4))
        XCTAssertTrue(onlyMe.isSelected)
        XCTAssertEqual(caption.value as? String, "Guest memory")
        XCTAssertFalse(v3Element("logASipV3.shareHub", in: app).exists)
        attachScreenshot(named: "guest-draft-return")
    }

    @MainActor
    func testJournalAccountMenuOpensSettings() throws {
        let app = launch(reset: true)
        app.buttons["Journal"].tap()
        XCTAssertFalse(app.buttons["Open your profile and Taste Passport"].exists)
        XCTAssertTrue(app.buttons["Open your profile"].waitForExistence(timeout: 3))
        app.buttons["Open your profile"].tap()
        tapAfterRevealing(app.buttons["Settings"], in: app, maximumSwipes: 12)

        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Coffee Preferences"].exists)
        XCTAssertTrue(app.buttons["Done"].exists)
    }

    @MainActor
    func testRepeatedTabSwitchingKeepsJournalInteractive() throws {
        let app = launch(reset: true)
        let map = app.buttons["mugshot.tab.map"]
        let feed = app.buttons["mugshot.tab.feed"]
        let saved = app.buttons["mugshot.tab.saved"]
        let journal = app.buttons["mugshot.tab.journal"]

        for pass in 1...4 {
            map.tap()
            XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 3), "Map failed on pass \(pass)")
            feed.tap()
            XCTAssertTrue(app.buttons["mugshot.screen.title.feed"].waitForExistence(timeout: 3), "Feed failed on pass \(pass)")
            saved.tap()
            XCTAssertTrue(saved.isSelected, "Saved failed on pass \(pass)")
            journal.tap()
            XCTAssertTrue(
                app.buttons["Open your profile"].waitForExistence(timeout: 3),
                "Journal stopped responding on pass \(pass)"
            )
        }

        app.buttons["Open your profile"].tap()
        let settings = app.buttons["Settings"]
        tapAfterRevealing(settings, in: app, maximumSwipes: 12)
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testReselectingFeedReturnsToScopeControls() throws {
        let app = launch(reset: true, extraArguments: ["--ui-testing-seed-adaptive-map"])
        let scopeMenu = app.buttons["mugshot.screen.title.feed"].firstMatch
        XCTAssertTrue(scopeMenu.waitForExistence(timeout: 5))
        let startingFrame = scopeMenu.frame
        XCTAssertGreaterThanOrEqual(startingFrame.height, 44)
        let firstCafe = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Sacramento Midtown Coffee")).firstMatch
        XCTAssertTrue(firstCafe.waitForExistence(timeout: 4))
        XCTAssertTrue(firstCafe.isHittable)

        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(scopeMenu.isHittable)
        XCTAssertEqual(scopeMenu.frame.minY, startingFrame.minY, accuracy: 1)
        XCTAssertFalse(firstCafe.isHittable)
        XCTAssertTrue(app.buttons["mugshot.screen.title.feed"].exists)

        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(firstCafe.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertEqual(scopeMenu.frame.minY, startingFrame.minY, accuracy: 1)
    }

    @MainActor
    func testJournalOmitsUnavailablePassportAndKeepsArchive() throws {
        let app = launch(reset: true)
        app.buttons["mugshot.tab.journal"].tap()
        let archive = app.buttons["Archive"]
        reveal(archive, in: app, maximumSwipes: 8)
        XCTAssertTrue(archive.exists)
        XCTAssertFalse(app.buttons["Taste Passport"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["tastePassport.upgradeHolding"].exists)
    }

    @MainActor
    func testPlainTextSearchAndDrinkNameRemainResponsive() throws {
        let app = launch(reset: true)
        app.buttons["mugshot.tab.map"].tap()
        for _ in 0..<3 {
            let search = app.textFields["map.search.query"]
            XCTAssertTrue(search.waitForExistence(timeout: 3))
            let focusStarted = Date()
            search.tap()
            search.typeText("coffee")
            XCTAssertLessThan(Date().timeIntervalSince(focusStarted), 10, "Opening search must not wait on the pasteboard service")
            XCTAssertTrue(app.buttons["map.search.cancel"].waitForExistence(timeout: 3))
            app.buttons["map.search.cancel"].tap()
        }
        app.buttons["Saved"].tap()
        let log = app.descendants(matching: .any).matching(
            identifier: "saved.cafe.logSip.00000000-0000-4000-8000-000000000002"
        ).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 3))
        tapAfterRevealing(log, in: app)
        let fallback = v3Element("logASipV3.photoFallback.missed", in: app)
        XCTAssertTrue(fallback.waitForExistence(timeout: 3))
        fallback.tap()
        let drink = app.textFields["logASipV3.drinkName"]
        let drinkFocusStarted = Date()
        tapAfterRevealing(drink, in: app)
        drink.typeText("Responsive latte\n")
        XCTAssertLessThan(Date().timeIntervalSince(drinkFocusStarted), 15, "Drink input must remain responsive")
        drink.tap()
        drink.typeText(" again\n")
        XCTAssertTrue((drink.value as? String)?.contains("Responsive latte") == true)
        XCTAssertTrue(v3Element("logASipV3.primaryAction", in: app).exists)
    }

    @MainActor
    func testMapShowsTheCompactRatingsLegend() throws {
        let app = launch(reset: true)
        app.buttons["mugshot.tab.map"].tap()

        XCTAssertTrue(app.staticTexts["Your ratings"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Cafe average when available · Sip average otherwise"].exists)
        XCTAssertEqual(app.staticTexts["High"].value as? String, "4.0 or higher")
        XCTAssertEqual(app.staticTexts["Mid"].value as? String, "3.0 to 3.9")
        XCTAssertEqual(app.staticTexts["Low"].value as? String, "Below 3.0")
        XCTAssertTrue(app.staticTexts["Tap a pin to see its source and evidence."].exists)
    }

    @MainActor
    func testV3HomeSipCompletesUnderTwoMinutes() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let app = launch(reset: true)
        let startedAt = Date()
        openV3HomeDraftToPublish(
            in: app,
            drinkName: "Timed cortado",
            caption: "A quick home sip"
        )
        publishV3(in: app)
        finishSuccessfulV3Sip(in: app)

        XCTAssertTrue(
            app.buttons["Add"].waitForExistence(timeout: 5),
            "Closing the V3 completion should restore the last non-Add tab and expose Add."
        )
        XCTAssertTrue(app.buttons["mugshot.tab.feed"].isSelected)
        let duration = Date().timeIntervalSince(startedAt)
        XCTAssertLessThan(duration, 120, "The V3 home sip journey took \(duration) seconds.")

        let attachment = XCTAttachment(
            string: "V3 home sip: \(String(format: "%.2f", duration))s"
        )
        attachment.name = "V3 home sip timing"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testEveryoneAudienceAndExplicitDraftRestoration() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let app = launch(reset: true)
        openV3HomeDraftToPublish(
            in: app,
            drinkName: "Draft restoration latte",
            caption: "A home sip worth remembering"
        )

        revealAudienceControls(in: app)
        let everyone = app.buttons["Everyone"].firstMatch
        XCTAssertTrue(everyone.waitForExistence(timeout: 2))
        everyone.tap()
        XCTAssertTrue(everyone.isSelected)

        app.terminate()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        app.buttons["Add"].tap()

        XCTAssertTrue(app.staticTexts["Log a Sip"].waitForExistence(timeout: 3))
        XCTAssertFalse(
            app.staticTexts["Review Mugshot"].exists,
            "Central Add should always open a fresh composer."
        )
        let resumeDraft = app.buttons["logASipV3.resumeDraft"]
        XCTAssertTrue(resumeDraft.waitForExistence(timeout: 2))
        resumeDraft.tap()

        XCTAssertTrue(
            app.staticTexts["Review Mugshot"].waitForExistence(timeout: 3),
            "Explicit Resume draft should restore the persisted publish step."
        )
        revealAudienceControls(in: app)
        XCTAssertTrue(app.buttons["Everyone"].firstMatch.isSelected, "The selected audience should restore with the draft.")
        XCTAssertEqual(
            v3Element("logASipV3.caption", in: app).value as? String,
            "A home sip worth remembering"
        )
        XCTAssertTrue(v3Element("logASipV3.primaryAction", in: app).isEnabled)
        attachScreenshot(named: "03 After - Publishing and restored draft")
    }

    @MainActor
    func testHomeReflectionFriendsSaveReopensWithScores() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let app = launch(reset: true)
        let drinkName = "Friends Chemex"
        openV3HomeDraftToPublish(
            in: app,
            drinkName: drinkName,
            caption: "Citrus, tea-like, silky"
        )
        publishV3(in: app, audience: "Friends")
        finishSuccessfulV3Sip(in: app)

        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        let savedDrink = app.staticTexts[drinkName]
        XCTAssertTrue(savedDrink.waitForExistence(timeout: 3))
        app.buttons["Open sip"].tap()

        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 3))
        let tasteEvidence = app.buttons["sip.detail.taste.toggle"]
        XCTAssertTrue(tasteEvidence.exists)
        XCTAssertFalse(app.staticTexts["Presentation"].exists)
        XCTAssertEqual(tasteEvidence.value as? String, "Collapsed")
    }

    @MainActor
    func testFeedSipUsesImmersivePourPushAndOwnerSurfaces() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let app = launch(reset: true)
        let drinkName = "Immersive cortado"
        openV3HomeDraftToPublish(
            in: app,
            drinkName: drinkName,
            caption: "An immersive pour worth remembering"
        )
        publishV3(in: app, audience: "Friends")
        finishSuccessfulV3Sip(in: app)

        app.buttons["Feed"].tap()
        XCTAssertTrue(app.staticTexts[drinkName].waitForExistence(timeout: 4))
        let openSip = app.buttons["Open sip"]

        XCTAssertTrue(openSip.waitForExistence(timeout: 3))
        openSip.tap()

        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
        let destination = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "feed.destination.")
        ).firstMatch
        XCTAssertTrue(destination.exists)
        XCTAssertTrue(app.buttons["sip.detail.taste.toggle"].exists)
        XCTAssertFalse(app.buttons["sip.detail.visitContext.toggle"].exists)
        XCTAssertFalse(app.buttons["mugshot.tab.feed"].exists, "The app dock should yield to sip detail.")
        XCTAssertTrue(app.buttons["Sip actions"].exists)

        app.buttons["Sip actions"].tap()
        XCTAssertTrue(app.buttons["Edit Sip"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Delete Sip"].exists)
        app.buttons["Edit Sip"].tap()

        XCTAssertTrue(app.staticTexts["Edit sip"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Caption"].exists)
        XCTAssertTrue(app.staticTexts["Public text shown below the photos"].exists)
        XCTAssertTrue(
            app.staticTexts[
                "Your structured journal notes stay unchanged in this editor."
            ].exists
        )
        XCTAssertTrue(app.buttons["Save"].exists)
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testSavedCafeEntryPointPreselectsCafeAndReopensSip() throws {
        let app = launch(reset: true)
        let drinkName = "Preselected cafe flat white"

        openV3SavedCafeDraftToPublish(in: app, drinkName: drinkName)
        publishV3(in: app, audience: "Friends")
        finishSuccessfulV3Sip(in: app)

        XCTAssertTrue(app.buttons["Feed"].waitForExistence(timeout: 5))
        app.buttons["Feed"].tap()
        let post = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open \(drinkName) at ")).firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 3))
        tapAfterRevealing(post, in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 3))
        let cafeLink = v3Element("sip.detail.cafe", in: app)
        XCTAssertTrue(cafeLink.waitForExistence(timeout: 3))
        XCTAssertTrue(cafeLink.label.contains("Mugshot Test Cafe"))
        cafeLink.tap()
        XCTAssertTrue(app.staticTexts["Mugshot Test Cafe"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Close cafe card"].exists)

        app.buttons["Close cafe card"].tap()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 2))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Journal"].waitForExistence(timeout: 3))
        app.buttons["Journal"].tap()
        let journalCard = journalCards(app, containing: drinkName).firstMatch
        XCTAssertTrue(journalCard.waitForExistence(timeout: 3))
        journalCard.press(forDuration: 0.8)
        let openCafe = app.buttons["Open cafe"].firstMatch
        XCTAssertTrue(openCafe.waitForExistence(timeout: 3))
        openCafe.tap()
        XCTAssertTrue(app.buttons["Close cafe card"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testCafePhotosAndCoverSurviveAnInterruptionAndAFailedSave() {
        let app = launch(reset: true, extraArguments: [
            "--ui-testing-photo-set", "--ui-testing-interrupt-auth-once"
        ])
        let name = "Chai cortado"
        openV3SavedCafeDraftToPublish(in: app, drinkName: name, chooseSecondPhoto: true)
        let onlyMe = app.buttons["logASipV3.visibility.audience.private"]
        let friends = app.buttons["logASipV3.visibility.audience.friends"]
        let photos = v3Element("logASipV3.publish.edit.photos", in: app)
        let caption = v3Element("logASipV3.caption", in: app)
        let receipt = v3Element("logASipV3.shareHub", in: app)
        if !onlyMe.isSelected { tapAfterRevealing(onlyMe, in: app) }
        XCTAssertTrue(onlyMe.isSelected)
        XCTAssertEqual(photos.value as? String, "3 photos")
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Sign back in to save. Your draft will stay here."].waitForExistence(timeout: 5))
        XCTAssertFalse(receipt.exists)
        XCTAssertTrue(onlyMe.isSelected)
        attachScreenshot(named: "session-interrupted")

        // Neither relaunch supplies photos. The three images and cover
        // must come from the saved draft and stay with this sip.
        for retry in [false, true] {
            relaunchAndOpenFreshAdd(in: app, extraArguments: ["--ui-testing-fail-first-save"])
            XCTAssertFalse(app.buttons["logASipV3.photos.thumbnail.0"].exists)
            let resume = app.buttons["logASipV3.resumeDraft"]
            XCTAssertTrue(resume.waitForExistence(timeout: 5))
            resume.tap()
            assertSipReview(in: app, timeout: 5)
            attachScreenshot(named: retry ? "photos-retry" : "photos-restored")
            XCTAssertEqual(photos.value as? String, "3 photos")
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Cover")).firstMatch.exists)
            XCTAssertEqual(caption.value as? String, "Cafe memory: \(name)")
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
            XCTAssertTrue(app.buttons["logASipV3.visibility.rawNote.private"].isSelected)
            if retry {
                XCTAssertTrue(friends.isSelected)
                XCTAssertTrue(v3Element("logASipV3.primaryAction", in: app).label.contains("Retry · Friends"))
            } else {
                XCTAssertTrue(onlyMe.isSelected)
                tapAfterRevealing(friends, in: app)
                XCTAssertTrue(friends.isSelected)
                tapV3PrimaryAction(in: app)
                XCTAssertTrue(app.staticTexts["We couldn’t finish this save. Your sip is safe—try again."].waitForExistence(timeout: 5))
                XCTAssertFalse(receipt.exists)
                XCTAssertTrue(friends.isSelected)
                attachScreenshot(named: "photos-save-failed")
            }
        }
        publishV3(in: app, audience: "Friends")
        XCTAssertTrue(app.staticTexts["logASipV3.confirmedAudience"].label.hasPrefix("Friends ·"))
        finishSuccessfulV3Sip(in: app)
        app.buttons["mugshot.tab.journal"].tap()
        let journal = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        XCTAssertEqual(journalCards(journal, containing: name).count, 1)
        XCTAssertFalse(journalCards(journal, containing: name).firstMatch.label.contains("Cafe memory:"))
        attachScreenshot(named: "photos-journal")
        tapAfterRevealing(journalCards(journal, containing: name).firstMatch, in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 4))
        attachScreenshot(named: "photos-detail")
        XCTAssertTrue(app.staticTexts["Cafe memory: \(name)"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(v3Element("sip.detail.photo.0", in: app).waitForExistence(timeout: 4))
    }

    @MainActor
    func testElsewhereKeepsTheSettingPrivateWithoutASettingRating() {
        let app = launch(reset: true)
        let name = "Apricot iced tea"
        let place = "Train window"
        let note = "A slow ride through the hills."
        app.buttons["Add"].tap()
        let elsewhere = app.buttons["logASipV3.context.elsewhere"]
        XCTAssertTrue(elsewhere.waitForExistence(timeout: 5))
        elsewhere.tap()
        XCTAssertTrue(elsewhere.isSelected)
        let next = v3Element("logASipV3.primaryAction", in: app)
        let missed = app.buttons["logASipV3.photoFallback.missed"]
        tapAfterRevealing(missed, in: app)
        let drink = v3Element("logASipV3.drinkName", in: app)
        tapAfterRevealing(drink, in: app)
        drink.typeText(name)
        dismissKeyboard(in: app)
        XCTAssertFalse(next.isEnabled)
        XCTAssertTrue(next.label.contains("Name this setting."))
        XCTAssertTrue(app.staticTexts["A setting is required. You can leave out the exact location."].exists)
        attachScreenshot(named: "elsewhere-required")
        let setting = v3Element("logASipV3.locationName", in: app)
        tapAfterRevealing(setting, in: app)
        setting.typeText(place)
        XCTAssertEqual(setting.value as? String, place)
        attachScreenshot(named: "elsewhere-typing")
        if app.keyboards.firstMatch.exists {
            let bottom = setting.frame.midY + max(25, setting.frame.height / 2)
            XCTAssertLessThanOrEqual(bottom, next.frame.minY - 10 + 0.5)
        }
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 5))
        XCTAssertFalse(next.isEnabled)
        tapAfterRevealing(v3Element("logASipV3.sipScore", in: app), in: app)
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["How was the setting?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[place].exists)
        XCTAssertTrue(app.staticTexts["Optional · how the setting shaped the memory"].exists)
        XCTAssertTrue(next.isEnabled)
        attachScreenshot(named: "elsewhere-optional")
        tapV3PrimaryAction(in: app)

        assertSipReview(in: app, timeout: 5)
        let onlyMe = app.buttons["logASipV3.visibility.audience.private"]
        let rawNote = app.buttons["logASipV3.visibility.rawNote.private"]
        XCTAssertTrue(onlyMe.isSelected)
        XCTAssertTrue(rawNote.isSelected)
        XCTAssertFalse(next.isEnabled)
        let caption = v3Element("logASipV3.caption", in: app)
        tapAfterRevealing(caption, in: app)
        caption.typeText(note)
        dismissKeyboard(in: app)
        XCTAssertTrue(next.label.contains("Save · Private"))
        attachScreenshot(named: "elsewhere-review")
        publishV3(in: app)
        XCTAssertTrue(app.staticTexts["logASipV3.confirmedAudience"].label.hasPrefix("Private ·"))
        attachScreenshot(named: "elsewhere-confirmed")
        XCTAssertFalse(app.staticTexts["In your Home journal"].exists)
        XCTAssertTrue(app.staticTexts["In your Journal"].exists)
        finishSuccessfulV3Sip(in: app)
        app.buttons["mugshot.tab.journal"].tap()
        let journal = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        attachScreenshot(named: "elsewhere-journal")
        XCTAssertEqual(journalCards(journal, containing: name).count, 1)
        XCTAssertFalse(journalCards(journal, containing: name).firstMatch.label.contains(note))
        XCTAssertTrue(journalCards(journal, containing: name).firstMatch.label.contains(place))
        XCTAssertFalse(journal.buttons[place].exists)
        tapAfterRevealing(journalCards(journal, containing: name).firstMatch, in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
        attachScreenshot(named: "elsewhere-detail")
        XCTAssertTrue(app.staticTexts[note].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts[place].exists)
        XCTAssertFalse(app.buttons["sip.detail.cafe"].exists)
    }

    @MainActor
    func testReturningFromChooseADifferentCafeKeepsTheReview() {
        let app = launch(reset: true, extraArguments: ["--ui-testing-reduce-motion"])
        openV3SavedCafeDraftToPublish(in: app, drinkName: "Cardamom latte")
        let friends = app.buttons["logASipV3.visibility.audience.friends"]
        tapAfterRevealing(friends, in: app)
        XCTAssertTrue(friends.isSelected)
        let opener = app.buttons["logASipV3.publish.edit.identity"]
        let bar = app.navigationBars["Edit Mugshot details"]
        let search = v3Element("logASipV3.cafeSearch.sheet", in: app)
        for _ in 0..<5 where !opener.isHittable { app.swipeDown() }
        XCTAssertTrue(opener.isHittable)
        opener.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        let change = app.buttons["Choose a different cafe"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 4))
        XCTAssertTrue(change.isHittable)
        attachScreenshot(named: "review-choose-other")
        change.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 4))
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        attachScreenshot(named: "review-change-cafe")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 4))
        assertSipReview(in: app, timeout: 4)
        XCTAssertTrue(app.staticTexts["Cardamom latte"].exists)
        XCTAssertTrue(app.staticTexts["Mugshot Test Cafe"].exists)
        XCTAssertEqual(v3Element("logASipV3.caption", in: app).value as? String, "Cafe memory: Cardamom latte")
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(app.buttons["logASipV3.primaryAction"].isEnabled)
        XCTAssertFalse(v3Element("logASipV3.shareHub", in: app).exists)
        attachScreenshot(named: "review-unchanged")
    }

    @MainActor
    func testOneAudienceCoversBothRawNotesBeforeSave() {
        let app = launch(reset: true)
        openV3SavedCafeDraftToPublish(in: app, drinkName: "Cocoa", includeNotes: true)

        let action = v3Element("logASipV3.primaryAction", in: app)
        let friends = app.buttons["logASipV3.visibility.audience.friends"]
        let onlyMe = app.buttons["logASipV3.visibility.rawNote.private"]
        let shared = app.buttons["logASipV3.visibility.rawNote.friends"]
        let publicNote = app.buttons["logASipV3.visibility.rawNote.everyone"]
        tapAfterRevealing(friends, in: app)
        XCTAssertTrue(onlyMe.isSelected)
        XCTAssertFalse(publicNote.isEnabled)
        tapAfterRevealing(shared, in: app)
        XCTAssertTrue(shared.isSelected)
        attachScreenshot(named: "raw-friends")
        let sharedAction = action.label
        let disclosure = app.staticTexts["logASipV3.rawNoteExplanation"].firstMatch
        let sharedMessage = disclosure.exists ? disclosure.label : ""

        tapAfterRevealing(onlyMe, in: app)
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(onlyMe.isSelected)
        attachScreenshot(named: "raw-private")
        XCTAssertTrue(sharedAction.contains("Publish · Friends"))
        XCTAssertTrue(sharedAction.contains("Raw note · Friends"))
        XCTAssertTrue(sharedMessage.contains("sip and cafe notes"))
        XCTAssertTrue(sharedMessage.contains("friends who can see this sip"))
        XCTAssertTrue(action.label.contains("Publish · Friends"))
        XCTAssertTrue(action.label.contains("Raw note · Private"))
        XCTAssertTrue(disclosure.label.hasPrefix("Only you can read"))
        XCTAssertFalse(v3Element("logASipV3.shareHub", in: app).exists)
    }

    @MainActor
    func testCafeFailureKeepsAudienceAndRetriesOnceIntoJournal() throws {
        // A center tap is exactly on the boundary between 2.5 and 3.
        // Exercise both halves, then save the same score on every device.
        func chooseThreeStars(_ control: XCUIElement) {
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
            let middle = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            middle.withOffset(CGVector(dx: -11, dy: 0)).tap()
            XCTAssertEqual(control.value as? String, "2.5 out of 5")
            middle.withOffset(CGVector(dx: 11, dy: 0)).tap()
            XCTAssertEqual(control.value as? String, "3.0 out of 5")
        }

        let app = launch(reset: true, extraArguments: ["--ui-testing-fail-first-save"])
        let name = "Maple cortado"
        app.buttons["Saved"].tap()
        let log = v3Element("saved.cafe.logSip.00000000-0000-4000-8000-000000000002", in: app)
        tapAfterRevealing(log, in: app)
        let missed = v3Element("logASipV3.photoFallback.missed", in: app)
        XCTAssertTrue(missed.waitForExistence(timeout: 4))
        attachScreenshot(named: "setup")
        missed.tap()
        let drink = v3Element("logASipV3.drinkName", in: app)
        tapAfterRevealing(drink, in: app)
        drink.typeText(name)
        XCTAssertEqual(drink.value as? String, name)
        attachScreenshot(named: "typing")
        if app.keyboards.firstMatch.exists {
            // The field has a 50 pt minimum height. Allow for the action
            // bar's 10 pt top inset, even when only the caret is exposed.
            let footer = v3Element("logASipV3.primaryAction", in: app)
            let fieldBottom = drink.frame.midY + max(25, drink.frame.height / 2)
            XCTAssertLessThanOrEqual(fieldBottom, footer.frame.minY - 10 + 0.5)
        }
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 4))
        chooseThreeStars(v3Element("logASipV3.sipScore", in: app))
        attachScreenshot(named: "sip-score")
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["How was the cafe?"].waitForExistence(timeout: 4))
        chooseThreeStars(v3Element("logASipV3.contextScore", in: app))
        attachScreenshot(named: "cafe-score")
        tapV3PrimaryAction(in: app)

        assertSipReview(in: app, timeout: 4)
        attachScreenshot(named: "review")
        let caption = v3Element("logASipV3.caption", in: app)
        tapAfterRevealing(caption, in: app)
        let note = "Rain at the window. Just enough maple."
        caption.typeText(note)
        XCTAssertEqual(caption.value as? String, note)
        dismissKeyboard(in: app)
        let friends = app.buttons["logASipV3.visibility.audience.friends"]
        let onlyMe = app.buttons["logASipV3.visibility.audience.private"]
        let everyone = app.buttons["logASipV3.visibility.audience.everyone"]
        let rawEveryone = app.buttons["logASipV3.visibility.rawNote.everyone"]
        let rawPrivate = app.buttons["logASipV3.visibility.rawNote.private"]
        let primary = v3Element("logASipV3.primaryAction", in: app)
        tapAfterRevealing(everyone, in: app)
        XCTAssertTrue(everyone.isSelected)
        XCTAssertTrue(primary.label.contains("Publish · Everyone"))
        tapAfterRevealing(rawEveryone, in: app)
        XCTAssertTrue(rawEveryone.isSelected)
        tapAfterRevealing(onlyMe, in: app)
        XCTAssertTrue(onlyMe.isSelected)
        XCTAssertFalse(rawEveryone.isEnabled)
        XCTAssertTrue(rawPrivate.isSelected)
        XCTAssertTrue(primary.label.contains("Save · Private"))
        tapAfterRevealing(friends, in: app)
        XCTAssertTrue(friends.isSelected)
        XCTAssertTrue(primary.label.contains("Publish · Friends"))
        XCTAssertTrue(rawPrivate.isSelected)
        XCTAssertFalse(rawEveryone.isEnabled)
        XCTAssertTrue(app.staticTexts["logASipV3.audienceExplanation"].label.contains("public profile"))
        attachScreenshot(named: "audience")
        tapV3PrimaryAction(in: app)
        let failure = app.staticTexts["We couldn’t finish this save. Your sip is safe—try again."]
        XCTAssertTrue(failure.waitForExistence(timeout: 4))
        XCTAssertFalse(v3Element("logASipV3.shareHub", in: app).exists)
        XCTAssertTrue(friends.isSelected)
        XCTAssertEqual(caption.value as? String, note)
        XCTAssertTrue(primary.label.contains("Retry · Friends"))
        attachScreenshot(named: "failed-save")

        relaunchAndOpenFreshAdd(in: app, extraArguments: ["--ui-testing-fail-first-save"])
        let resume = app.buttons["logASipV3.resumeDraft"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        attachScreenshot(named: "failed-save-offered")
        resume.tap()
        assertSipReview(in: app, timeout: 4)
        XCTAssertTrue(friends.isSelected)
        XCTAssertEqual(caption.value as? String, note)
        XCTAssertTrue(rawPrivate.isSelected)
        XCTAssertTrue(primary.label.contains("Retry · Friends"))
        attachScreenshot(named: "retry")
        publishV3(in: app, audience: "Friends")
        XCTAssertTrue(app.staticTexts["logASipV3.confirmedAudience"].label.hasPrefix("Friends ·"))
        XCTAssertFalse(primary.exists)
        attachScreenshot(named: "confirmed")
        finishSuccessfulV3Sip(in: app)
        app.buttons["mugshot.tab.journal"].tap()
        let journal = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        attachScreenshot(named: "journal-retrieved")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "journey-journal-tree"
        tree.lifetime = .keepAlways
        add(tree)
        XCTAssertEqual(journalCards(journal, containing: name).count, 1)
        XCTAssertFalse(journalCards(journal, containing: name).firstMatch.label.contains(note))
        let card = journalCards(journal, containing: name).firstMatch
        XCTAssertTrue(card.label.contains("Sip score 3.0 out of 5"))
        XCTAssertTrue(card.label.contains("Cafe score 3.0 out of 5"))
        XCTAssertFalse(card.label.contains("Mugshot score"))
        tapAfterRevealing(journalCards(journal, containing: name).firstMatch, in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 4))
        attachScreenshot(named: "opened")
        XCTAssertTrue(app.staticTexts[note].firstMatch.waitForExistence(timeout: 4))
    }

    @MainActor
    func testCafeFollowUpKeepsBothMemoriesAtOnePlace() {
        let app = launch(reset: true)
        let first = "Rose cortado"
        let second = "Mint latte"
        openV3SavedCafeDraftToPublish(in: app, drinkName: first)
        publishV3(in: app)
        tapAfterRevealing(app.buttons["Pour another one"], in: app)
        completeCurrentV3CafeDraftToPublish(in: app, drinkName: second)
        // The local fixture saves each visit with its own audience.
        let action = v3Element("logASipV3.primaryAction", in: app)
        XCTAssertTrue(action.label.contains("Save · Private"), action.label)
        publishV3(in: app)
        let receipt = app.staticTexts["logASipV3.confirmedAudience"].label
        XCTAssertTrue(receipt.hasPrefix("Private ·"), receipt)
        XCTAssertFalse(receipt.contains("visit’s audience"))
        finishSuccessfulV3Sip(in: app)
        app.buttons["mugshot.tab.journal"].tap()
        let journal = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        XCTAssertEqual(journalCards(journal, containing: first).count, 1)
        XCTAssertEqual(journalCards(journal, containing: second).count, 1)
        attachScreenshot(named: "two-sips")
    }

    @MainActor
    func testCentralAddStartsFreshAfterRelaunchFromAConfirmedCafeSip() {
        let app = launch(reset: true)
        let firstDrink = "Elsewhere cortado"
        openV3SavedCafeDraftToPublish(in: app, drinkName: firstDrink)
        publishV3(in: app)
        XCTAssertTrue(app.buttons["Pour another one"].exists)
        attachScreenshot(named: "receipt-before-termination")

        relaunchAndOpenFreshAdd(in: app)
        // Termination before Done leaves a durable completion copy on disk.
        // It must never replace the fresh Add screen automatically.
        let resume = app.buttons["logASipV3.resumeDraft"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        attachScreenshot(named: "fresh-add-after-receipt")
        app.buttons["Close Log a Sip"].firstMatch.tap()
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        journal.tap()
        let history = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        attachScreenshot(named: "one-confirmed-sip")
        // Both the unfinished handoff and the confirmed row carry the
        // drink name. Only a confirmed row has a journal.sip identifier.
        XCTAssertTrue(history.buttons["Discard \(firstDrink)"].exists)
        XCTAssertEqual(journalCards(history, containing: "Mugshot Test Cafe").count, 1)
        let indicator = history.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", firstDrink, "Also in Journal")
        )
        XCTAssertEqual(indicator.count, 1)

        // Use the local fixture's idempotent upsert to check the same visit
        // remains unique even after deliberately selecting the saved copy.
        app.buttons["mugshot.tab.add"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        resume.tap()
        assertSipReview(in: app, timeout: 5)
        XCTAssertEqual(v3Element("logASipV3.caption", in: app).value as? String, "Cafe memory: \(firstDrink)")
        XCTAssertTrue(app.buttons["Private"].firstMatch.isSelected)
        attachScreenshot(named: "resumed-confirmed-copy")
        publishV3(in: app)
        finishSuccessfulV3Sip(in: app)
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        journal.tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        attachScreenshot(named: "resaved-single-sip")
        XCTAssertFalse(history.buttons["Discard \(firstDrink)"].exists)
        XCTAssertEqual(indicator.count, 0)
        XCTAssertEqual(journalCards(history, containing: firstDrink).count, 1)
        XCTAssertEqual(journalCards(history, containing: "Mugshot Test Cafe").count, 1)
        app.buttons["mugshot.tab.add"].tap()
        XCTAssertTrue(v3Element("logASipV3.drinkName", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(resume.exists)
    }

    @MainActor
    func testCafeFollowUpResumesExplicitlyAfterRelaunch() {
        let app = launch(reset: true)
        let firstDrink = "First cortado"
        let secondDrink = "Session espresso"
        openV3SavedCafeDraftToPublish(in: app, drinkName: firstDrink)
        publishV3(in: app)
        tapAfterRevealing(app.buttons["Pour another one"], in: app, maximumSwipes: 16)
        completeCurrentV3CafeDraftToPublish(in: app, drinkName: secondDrink)
        attachScreenshot(named: "follow-up-interrupted")

        relaunchAndOpenFreshAdd(in: app)
        let resume = app.buttons["logASipV3.resumeDraft"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        attachScreenshot(named: "follow-up-offered")
        resume.tap()
        assertSipReview(in: app, timeout: 5)
        XCTAssertEqual(v3Element("logASipV3.caption", in: app).value as? String, "Cafe memory: \(secondDrink)")
        XCTAssertTrue(app.buttons["Private"].firstMatch.isSelected)
        attachScreenshot(named: "follow-up-recovered")
        publishV3(in: app)
        finishSuccessfulV3Sip(in: app)

        app.buttons["mugshot.tab.journal"].tap()
        let journal = app.scrollViews.containing(.staticText, identifier: "Recent sips").firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        XCTAssertEqual(journalCards(journal, containing: firstDrink).count, 1)
        XCTAssertEqual(journalCards(journal, containing: secondDrink).count, 1)
        XCTAssertEqual(journalCards(journal, containing: "Mugshot Test Cafe").count, 2)
        attachScreenshot(named: "two-sips-after-relaunch")
    }

    @MainActor
    private func relaunchAndOpenFreshAdd(in app: XCUIApplication, extraArguments: [String] = []) {
        // IOS-007 requires an explicit choice before resuming prior work.
        app.terminate()
        app.launchArguments = ["--ui-testing"] + extraArguments
        app.launch()
        let add = app.buttons["mugshot.tab.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 6))
        add.tap()
        let drink = v3Element("logASipV3.drinkName", in: app)
        XCTAssertTrue(drink.waitForExistence(timeout: 4))
        let value = drink.value as? String
        XCTAssertTrue(value == "" || (value != nil && value == drink.placeholderValue), "A fresh sip must have an empty drink field.")
        XCTAssertEqual(v3Element("logASipV3.cafe.selector", in: app).value as? String, "Choose a cafe")
        XCTAssertFalse(v3Element("logASipV3.photoFallback.missed", in: app).isSelected)
        XCTAssertFalse(v3Element("logASipV3.shareHub", in: app).exists)
        XCTAssertFalse(app.buttons["Pour another one"].exists)
    }

    @MainActor
    func testPhotoDraftSurvivesFailedSaveRelaunchAndRetry() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let failureArguments = ["--ui-testing-seed-photo", "--ui-testing-fail-first-save"]
        let app = launch(reset: true, extraArguments: failureArguments)
        let drinkName = "Recovered photo cappuccino"

        openV3HomeDraftToPublish(
            in: app,
            drinkName: drinkName,
            caption: "A recovered photo memory",
            usesSeededPhoto: true
        )
        revealAudienceControls(in: app)
        app.buttons["Friends"].firstMatch.tap()
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["We couldn’t finish this save. Your sip is safe—try again."].waitForExistence(timeout: 2))
        XCTAssertTrue(v3Element("logASipV3.primaryAction", in: app).isEnabled)

        app.terminate()
        app.launchArguments = ["--ui-testing"] + failureArguments
        app.launch()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        app.buttons["Add"].tap()

        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 3))
        revealAudienceControls(in: app)
        XCTAssertTrue(app.buttons["Friends"].firstMatch.isSelected)
        let photoEditor = v3Element("logASipV3.publish.edit.photos", in: app)
        XCTAssertTrue(photoEditor.waitForExistence(timeout: 3))
        XCTAssertEqual(photoEditor.value as? String, "1 photo")
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(v3Element("logASipV3.shareHub", in: app).waitForExistence(timeout: 5))
        finishSuccessfulV3Sip(in: app)

        XCTAssertTrue(app.buttons["Feed"].waitForExistence(timeout: 5))
        app.buttons["Feed"].tap()
        XCTAssertTrue(app.staticTexts[drinkName].waitForExistence(timeout: 3))
        app.buttons["Open sip"].tap()
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["No photo saved"].exists)
    }

    @MainActor
    func testAuthenticationInterruptionKeepsPrivateDraftUntilRelaunch() throws {
        try XCTSkipIf(true, "Superseded by the unified Home quick-log journeys in HomeRecipesJourneyUITests.")

        let app = launch(reset: true, extraArguments: ["--ui-testing-interrupt-auth-once"])
        let drinkName = "Interrupted auth mocha"

        openV3HomeDraftToPublish(
            in: app,
            drinkName: drinkName,
            caption: "A private draft that survives authentication changes"
        )
        revealAudienceControls(in: app)
        XCTAssertTrue(app.buttons["Private"].firstMatch.isSelected)
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Sign back in to save. Your draft will stay here."].waitForExistence(timeout: 2))

        app.terminate()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        app.buttons["Add"].tap()

        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 3))
        revealAudienceControls(in: app)
        XCTAssertTrue(app.buttons["Private"].firstMatch.isSelected)
        XCTAssertTrue(app.staticTexts[drinkName].exists)
        XCTAssertEqual(
            v3Element("logASipV3.caption", in: app).value as? String,
            "A private draft that survives authentication changes"
        )
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(v3Element("logASipV3.shareHub", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["Mugshot saved."].exists
                || app.staticTexts["Mugshot saved"].exists
        )
    }

    @MainActor
    func testGuidedCoreStepsPassAccessibilityAudit() throws {
        let app = launch(reset: true, extraArguments: ["--ui-testing-seed-photo"])
        app.buttons["Add"].tap()
        let home = v3Element("logASipV3.context.home", in: app)
        XCTAssertTrue(home.waitForExistence(timeout: 3))
        home.tap()
        let quickLog = app.buttons["logASipV3.home.quick"]
        XCTAssertTrue(quickLog.waitForExistence(timeout: 4))
        try auditCapture("Home setup", in: app)
        quickLog.tap()
        let drinkField = v3Element("logASipV3.drinkName", in: app)
        XCTAssertTrue(drinkField.waitForExistence(timeout: 4))
        try auditCapture("Quick log", in: app)
        tapAfterRevealing(drinkField, in: app)
        drinkField.typeText("Accessibility audit cortado")
        XCTAssertEqual(drinkField.value as? String, "Accessibility audit cortado")
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 4))
        try auditCapture("Home score", in: app)

        // Home uses the same review page before saving a private sip.
        let sipScore = v3Element("logASipV3.sipScore", in: app)
        tapAfterRevealing(sipScore, in: app)
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 5))
        try auditCapture("Private Home review", in: app)
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
        try auditCapture("Saved privately", in: app)
    }

    @MainActor
    private func auditCapture(_ step: String, in app: XCUIApplication) throws {
        let previous = continueAfterFailure
        continueAfterFailure = true
        defer { continueAfterFailure = previous }
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
            let node = issue.element.map { "\($0.debugDescription) \($0.frame) \($0.identifier) \($0.label)" }
            let diagnostic = XCTAttachment(string: "\(issue.detailedDescription)\n\(node ?? "Unattributed")")
            diagnostic.name = "\(step) accessibility"
            diagnostic.lifetime = .keepAlways
            self.add(diagnostic)
            return false
        }
    }

    @MainActor
    func testPolishedTabSurfacesPassAccessibilityAudit() throws {
        // These screens are independently reachable. Report every issue on a
        // pass so a problem on Map cannot mask one in Journal.
        continueAfterFailure = true
        let app = launch(reset: true)

        app.buttons["mugshot.tab.map"].tap()
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
            if issue.element?.label == "Legal",
               issue.element?.elementType == .link {
                return true
            }
            let elementDescription = issue.element.map {
                "\($0.debugDescription)\nFrame: \($0.frame)\nLabel: \($0.label)\nIdentifier: \($0.identifier)"
            } ?? "No associated element"
            let attachment = XCTAttachment(
                string: "\(issue.compactDescription)\n\(issue.detailedDescription)\n\(elementDescription)"
            )
            attachment.name = "Map accessibility audit diagnostic"
            attachment.lifetime = .keepAlways
            self.add(attachment)
            return false
        }

        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.buttons["mugshot.screen.title.feed"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
            let node = issue.element.map { "\($0.debugDescription) \($0.frame) \($0.identifier) \($0.label)" }
            let diagnostic = XCTAttachment(string: "\(issue.detailedDescription)\n\(node ?? "Unattributed")")
            diagnostic.name = "Feed accessibility"
            diagnostic.lifetime = .keepAlways
            self.add(diagnostic)
            return false
        }

        app.buttons["mugshot.tab.saved"].tap()
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 3))
        // Saved's text reflow is covered by
        // SavedCafeRedesignUITests.testAccessibilityXXXLReflowsSavedAndDetail.
        // Keep the actionable per-element audits here; iOS 27 reports the
        // transient Dynamic Type sweep as an anonymous text-clipped node.
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])

        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped, .trait]) { issue in
            let elementDescription = issue.element.map {
                "\($0.debugDescription)\nFrame: \($0.frame)\nLabel: \($0.label)\nIdentifier: \($0.identifier)"
            } ?? "No associated element"
            let attachment = XCTAttachment(
                string: "\(issue.compactDescription)\n\(issue.detailedDescription)\n\(elementDescription)"
            )
            attachment.name = "Accessibility audit diagnostic"
            attachment.lifetime = .keepAlways
            self.add(attachment)
            return false
        }
    }

    @MainActor
    private func launch(reset: Bool, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + (reset ? ["--ui-testing-reset"] : []) + extraArguments
        app.launch()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func v3Element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func assertSipReview(
        in app: XCUIApplication,
        timeout: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let header = app.staticTexts["mugshot.screen.title.publish mugshot"]
        XCTAssertTrue(header.waitForExistence(timeout: timeout), file: file, line: line)
        XCTAssertEqual(header.label, "Review Mugshot", file: file, line: line)
    }

    @MainActor
    private func tapV3PrimaryAction(in app: XCUIApplication) {
        let action = v3Element("logASipV3.primaryAction", in: app)
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        XCTAssertTrue(action.isEnabled)
        tapAfterRevealing(action, in: app)
    }

    @MainActor
    private func openV3HomeDraftToPublish(
        in app: XCUIApplication,
        drinkName: String,
        caption: String,
        usesSeededPhoto: Bool = false
    ) {
        app.buttons["Add"].tap()

        let home = v3Element("logASipV3.context.home", in: app)
        XCTAssertTrue(home.waitForExistence(timeout: 3))
        home.tap()

        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Brew this version"].waitForExistence(timeout: 3))
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["What changed?"].waitForExistence(timeout: 3))
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(app.staticTexts["Brew complete"].waitForExistence(timeout: 3))

        if usesSeededPhoto {
            tapAfterRevealing(
                v3Element("logASipV3.photos.thumbnail.0", in: app),
                in: app,
                maximumSwipes: 12
            )
        } else {
            let missedPhoto = v3Element("logASipV3.photoFallback.missed", in: app)
            tapAfterRevealing(missedPhoto, in: app, maximumSwipes: 12)
        }

        let drinkField = v3Element("logASipV3.drinkName", in: app)
        tapAfterRevealing(drinkField, in: app)
        let existingDrinkName = (drinkField.value as? String)?.count ?? 0
        drinkField.typeText(
            String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingDrinkName)
        )
        typeTextReliably(drinkName, into: drinkField)
        if !app.staticTexts["How was the sip?"].waitForExistence(timeout: 1) {
            tapV3PrimaryAction(in: app)
        }
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 3))

        let sipScore = v3Element("logASipV3.sipScore", in: app)
        tapAfterRevealing(sipScore, in: app)

        XCTAssertTrue(app.staticTexts["Would you make it again?"].waitForExistence(timeout: 3))
        tapAfterRevealing(v3Element("logASipV3.homeMakeAgain.yes", in: app), in: app)
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["Save your brew"].waitForExistence(timeout: 3))
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 3))
        let captionField = v3Element("logASipV3.caption", in: app)
        tapAfterRevealing(captionField, in: app)
        typeTextReliably(caption, into: captionField)
        dismissKeyboard(in: app)
    }

    @MainActor
    func testSavedSipSharesReceiptAndEditsAllThreeCollages() {
        let app = launch(reset: true, extraArguments: ["--ui-testing-photo-set", "--ui-testing-reduce-motion"])
        openV3SavedCafeDraftToPublish(
            in: app, drinkName: "Latte", chooseSecondPhoto: true, includeNotes: true
        )
        attachScreenshot(named: "review-collage")
        publishV3(in: app)
        attachScreenshot(named: "receipt-collage")
        tapAfterRevealing(app.buttons["logASipV3.receipt.share"], in: app)
        let warning = app.alerts["Share beyond your Mugshot audience?"]
        XCTAssertTrue(warning.waitForExistence(timeout: 4))
        warning.buttons["Continue"].tap()
        let edit = app.cells["Edit collage"].firstMatch
        guard edit.waitForExistence(timeout: 8) else {
            attachScreenshot(named: "sheet-unavailable")
            XCTFail("The share sheet must offer Edit collage")
            return
        }
        if !edit.isHittable { app.swipeUp() }
        attachScreenshot(named: "native-sheet")
        edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)).tap()
        let receipt = app.buttons["collage.style.receipt"]
        guard receipt.waitForExistence(timeout: 5) else {
            attachScreenshot(named: "editor-unavailable")
            XCTFail("Opening the collage editor should start on Receipt")
            return
        }
        XCTAssertTrue(receipt.isSelected)
        attachScreenshot(named: "editor-receipt")
        for style in ["prints", "edge"] {
            let option = app.buttons["collage.style." + style]
            option.tap()
            XCTAssertTrue(option.isSelected)
            attachScreenshot(named: "editor-" + style)
        }
        app.buttons["collage.done"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        attachScreenshot(named: "edited-sheet")
    }

    @MainActor
    private func openV3SavedCafeDraftToPublish(
        in app: XCUIApplication,
        drinkName: String,
        chooseSecondPhoto: Bool = false,
        includeNotes: Bool = false
    ) {
        app.buttons["Saved"].tap()
        XCTAssertTrue(app.staticTexts["Mugshot Test Cafe"].waitForExistence(timeout: 3))
        let cafeCardAction = app.descendants(matching: .any).matching(
            identifier: "saved.cafe.logSip.00000000-0000-4000-8000-000000000002"
        ).firstMatch
        XCTAssertTrue(cafeCardAction.waitForExistence(timeout: 3))
        tapAfterRevealing(cafeCardAction, in: app)
        completeCurrentV3CafeDraftToPublish(
            in: app, drinkName: drinkName, chooseSecondPhoto: chooseSecondPhoto, includeNotes: includeNotes
        )
    }

    @MainActor
    private func completeCurrentV3CafeDraftToPublish(
        in app: XCUIApplication,
        drinkName: String,
        chooseSecondPhoto: Bool = false,
        includeNotes: Bool = false
    ) {
        let cafe = v3Element("logASipV3.context.cafe", in: app)
        XCTAssertTrue(cafe.waitForExistence(timeout: 3))
        XCTAssertTrue(cafe.isSelected)
        XCTAssertEqual(
            v3Element("logASipV3.cafe.selector", in: app).value as? String,
            "Mugshot Test Cafe"
        )

        if chooseSecondPhoto {
            let second = app.buttons["logASipV3.photos.thumbnail.1"]
            XCTAssertTrue(second.waitForExistence(timeout: 5))
            second.tap()
            XCTAssertEqual(second.value as? String, "Cover")
            attachScreenshot(named: "photos-selected")
        } else {
            let missedPhoto = v3Element("logASipV3.photoFallback.missed", in: app)
            XCTAssertTrue(missedPhoto.waitForExistence(timeout: 2))
            missedPhoto.tap()
        }

        let drinkField = v3Element("logASipV3.drinkName", in: app)
        tapAfterRevealing(drinkField, in: app)
        typeTextReliably(drinkName, into: drinkField)
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 3))
        tapAfterRevealing(v3Element("logASipV3.sipScore", in: app), in: app)
        if includeNotes {
            let note = app.textViews["Sip note"].firstMatch
            tapAfterRevealing(note, in: app)
            note.typeText("Toasty.")
            XCTAssertEqual(note.value as? String, "Toasty.")
            dismissKeyboard(in: app)
        }
        tapV3PrimaryAction(in: app)

        XCTAssertTrue(app.staticTexts["How was the cafe?"].waitForExistence(timeout: 3))
        tapAfterRevealing(v3Element("logASipV3.contextScore", in: app), in: app)
        if includeNotes {
            let note = app.textViews["Cafe note"].firstMatch
            tapAfterRevealing(note, in: app)
            note.typeText("Our table.")
            XCTAssertEqual(note.value as? String, "Our table.")
            dismissKeyboard(in: app)
        }
        tapV3PrimaryAction(in: app)

        assertSipReview(in: app, timeout: 3)
        let captionField = v3Element("logASipV3.caption", in: app)
        tapAfterRevealing(captionField, in: app)
        typeTextReliably("Cafe memory: \(drinkName)", into: captionField)
        dismissKeyboard(in: app)
    }

    @MainActor
    private func publishV3(
        in app: XCUIApplication,
        audience: String = "Private"
    ) {
        let audienceButton = app.buttons.matching(
            NSPredicate(
                format: "label == %@ AND identifier != %@",
                audience,
                "mugshot.screen.title.feed"
            )
        ).firstMatch
        XCTAssertTrue(audienceButton.waitForExistence(timeout: 2))
        if !audienceButton.isSelected {
            tapAfterRevealing(audienceButton, in: app)
        }
        tapV3PrimaryAction(in: app)
        XCTAssertTrue(v3Element("logASipV3.shareHub", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["Mugshot saved."].exists
                || app.staticTexts["Mugshot saved"].exists
        )
    }

    @MainActor
    private func typeTextReliably(
        _ value: String,
        into field: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for character in value {
            field.typeText(String(character))
        }
        XCTAssertEqual(field.value as? String, value, file: file, line: line)
    }

    @MainActor
    private func finishSuccessfulV3Sip(in app: XCUIApplication) {
        XCTAssertTrue(v3Element("logASipV3.shareHub", in: app).waitForExistence(timeout: 5))
        let close = app.buttons["Done"]
        XCTAssertTrue(close.waitForExistence(timeout: 2))
        close.tap()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func revealAudienceControls(in app: XCUIApplication) {
        let audience = app.staticTexts["Audience"]
        reveal(audience, in: app, maximumSwipes: 12)
        XCTAssertTrue(audience.isHittable)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, maximumSwipes: Int) {
        var swipes = 0
        while swipes < maximumSwipes, !element.isHittable {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.exists)
    }

    @MainActor
    private func dismissKeyboard(in app: XCUIApplication) {
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 2))
        done.tap()
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 1))
    }

    @MainActor
    private func tapAfterRevealing(
        _ element: XCUIElement, in app: XCUIApplication, maximumSwipes: Int = 8, above dock: XCUIElement? = nil
    ) {
        let pinnedAction = dock ?? v3Element("logASipV3.primaryAction", in: app)
        var swipes = 0
        while swipes < maximumSwipes {
            guard element.exists else {
                app.swipeUp()
                swipes += 1
                continue
            }
            let isCoveredByPinnedAction = pinnedAction.exists
                && element.identifier != "logASipV3.primaryAction"
                && element.frame.maxY > pinnedAction.frame.minY - 8
            if element.isHittable && !isCoveredByPinnedAction {
                break
            }
            // A full flick on compact screens can move the entire field past
            // the toolbar. Keep each scroll within the readable viewport.
            let up = element.frame.midY >= app.frame.midY
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: up ? 0.67 : 0.31))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: up ? 0.31 : 0.67))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            swipes += 1
        }
        let exists = element.waitForExistence(timeout: 5)
        let isCoveredByPinnedAction = exists
            && pinnedAction.exists
            && element.identifier != "logASipV3.primaryAction"
            && element.frame.maxY > pinnedAction.frame.minY - 8
        XCTAssertTrue(
            exists
                && element.isHittable
                && !isCoveredByPinnedAction,
            "Expected \(element) to be visible and tappable after scrolling."
        )
        element.tap()
    }

}
