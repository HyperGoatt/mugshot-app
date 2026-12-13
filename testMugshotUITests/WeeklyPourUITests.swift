import XCTest

final class WeeklyPourUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testCompleteStoryCaptionArchiveAndPrivateSharePreview() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        capture(app, "01-cover")
        app.buttons["weeklyPour.next"].tap()
        capture(app, "02-moments")
        app.buttons["weeklyPour.next"].tap()
        let memory = app.buttons["weeklyPour.turnMemory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 3))
        capture(app, "03-standout")
        memory.tap()
        XCTAssertTrue(memory.label.contains("Found my new favorite corner"))
        capture(app, "04-caption")
        memory.tap()
        app.buttons["weeklyPour.next"].tap()
        capture(app, "05-places")
        app.buttons["weeklyPour.next"].tap()
        capture(app, "06-repeat")
        app.buttons["weeklyPour.next"].tap()
        let share = app.buttons["weeklyPour.sharePreview"]
        if !share.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(share.isHittable)
        capture(app, "07-keepsake")
        share.tap()
        XCTAssertTrue(app.buttons["weeklyPour.shareImage"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["3"].exists)
        let toggle = app.switches["weeklyPour.includePrivate"]
        if !toggle.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(toggle.exists)
        capture(app, "08-share-default")
        toggle.tap()
        app.scrollViews.firstMatch.swipeDown()
        XCTAssertTrue(app.staticTexts["5"].exists)
        capture(app, "09-share-opt-in")
        app.buttons["Done"].tap()
        app.buttons["weeklyPour.archive"].tap()
        XCTAssertTrue(app.navigationBars["Your Weekly Pours"].waitForExistence(timeout: 3))
        capture(app, "10-archive")
    }

    @MainActor func testQuietWeekHasImmediateExitAndJournalInvitation() throws {
        let app = launch(state: "quiet")
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["weeklyPour.previous"].exists)
        XCTAssertFalse(app.buttons["weeklyPour.sharePreview"].exists)
        capture(app, "11-quiet")
        app.buttons["weeklyPour.next"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.invitation"].waitForExistence(timeout: 3))
        capture(app, "12-journal-invitation")
        app.buttons["weeklyPour.invitation"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.close"].exists)
    }

    @MainActor func testOneSipHasAShorterStory() throws {
        let app = launch(state: "single")
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        capture(app, "13-single")
        app.buttons["weeklyPour.next"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.turnMemory"].exists)
        app.buttons["weeklyPour.next"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.sharePreview"].exists)
    }

    @MainActor func testPhotoFreeAndUnratedWeeksRemainHonest() throws {
        let app = launch(state: "no-photo")
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        capture(app, "14-no-photo")
        app.buttons["weeklyPour.next"].tap()
        app.buttons["weeklyPour.next"].tap()
        capture(app, "15-no-photo-standout")
        app.terminate()
        let unrated = launch(state: "unrated")
        XCTAssertTrue(unrated.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        unrated.buttons["weeklyPour.next"].tap()
        unrated.buttons["weeklyPour.next"].tap()
        XCTAssertFalse(unrated.staticTexts["YOUR HIGHEST-RATED SIP"].exists)
        capture(unrated, "16-unrated")
    }

    @MainActor func testAllPrivateShareStartsEmptyUntilExplicitInclusion() throws {
        let app = launch(state: "private")
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        for _ in 0..<5 { app.buttons["weeklyPour.next"].tap() }
        let share = app.buttons["weeklyPour.sharePreview"]
        if !share.isHittable { app.scrollViews.firstMatch.swipeUp() }
        share.tap()
        let export = app.buttons["weeklyPour.shareImage"]
        XCTAssertTrue(export.waitForExistence(timeout: 3))
        XCTAssertFalse(export.isEnabled)
        let toggle = app.switches["weeklyPour.includePrivate"]
        if !toggle.isHittable { app.scrollViews.firstMatch.swipeUp() }
        capture(app, "private-before-choice")
        toggle.tap()
        XCTAssertTrue(export.isEnabled)
        capture(app, "17-private-opt-in")
    }

    @MainActor func testLargestTextReduceMotionKeepsNavigationReachable() throws {
        let app = launch(extra: ["--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"])
        XCTAssertTrue(app.buttons["weeklyPour.next"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["weeklyPour.next"].isHittable)
        capture(app, "18-largest-text")
        app.buttons["weeklyPour.next"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.previous"].isHittable)
        app.buttons["weeklyPour.next"].tap()
        XCTAssertTrue(app.buttons["weeklyPour.next"].isHittable)
        capture(app, "19-largest-highlight")
    }

    @MainActor func testReducedMotionKeepsTheCoverAndControlsReadable() {
        let app = launch(extra: ["--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        capture(app, "cover-resting")
        let lock = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "just for you")).firstMatch
        XCTAssertTrue(lock.exists)
        XCTAssertLessThanOrEqual(lock.frame.maxY, next.frame.minY)
        for name in ["moments", "standout", "places", "repeat", "keepsake"] {
            next.tap()
            capture(app, name + "-resting")
        }
        XCTAssertLessThanOrEqual(next.frame.width, 500)
    }

    @MainActor func testPhotoFreeCaptionHasAnAccuratePromptAndCanTurnBack() {
        let app = launch(state: "no-photo", extra: ["--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        next.tap()
        let memory = app.buttons["weeklyPour.turnMemory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        capture(app, "standout-no-photo")
        app.scrollViews.firstMatch.swipeUp()
        capture(app, "standout-cue")
        let cue = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Tap the photo")).firstMatch
        XCTAssertFalse(cue.exists)
        XCTAssertFalse(memory.label.localizedCaseInsensitiveContains("photo"))
        memory.tap()
        XCTAssertTrue(memory.label.contains("Found my new favorite corner"))
        XCTAssertFalse(memory.label.localizedCaseInsensitiveContains("photo"))
        capture(app, "caption-no-photo")
        memory.tap()
        XCTAssertTrue(memory.label.contains("Vanilla latte"))
    }

    @MainActor func testReadableButtonsAndPrivatePreviewAtLargestSize() {
        let app = launch(state: "private", extra: ["--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        capture(app, "cover-accessible")
        for index in 1...5 {
            next.tap()
            let previous = app.buttons["weeklyPour.previous"]
            XCTAssertTrue(previous.isHittable)
            XCTAssertGreaterThanOrEqual(previous.frame.width, 44)
            capture(app, "chapter-\(index)-accessible")
            XCTAssertLessThanOrEqual(next.frame.height, 100)
        }
        let preview = app.buttons["weeklyPour.sharePreview"]
        reveal(preview, app: app)
        capture(app, "preview-entry-accessible")
        preview.tap()
        let share = app.buttons["weeklyPour.shareImage"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertFalse(share.isEnabled)
        capture(app, "preview-accessible")
        let counts = app.switches["weeklyPour.includePrivate"].firstMatch
        reveal(counts, app: app)
        XCTAssertLessThanOrEqual(counts.frame.maxY, share.frame.minY)
        capture(app, "private-accessible")
        counts.tap()
        XCTAssertTrue(share.isEnabled)
        capture(app, "included-accessible")
        app.buttons["Done"].firstMatch.tap()
        reveal(preview, app: app)
        preview.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertFalse(share.isEnabled)
    }

    @MainActor func testRetryingAPhotoDoesNotTurnTheMemory() {
        let app = launch(state: "media-retry", extra: ["--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        next.tap()
        let retry = app.buttons["Photo unavailable. Retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        let memory = app.buttons["weeklyPour.turnMemory"]
        XCTAssertGreaterThanOrEqual(memory.frame.height, 44)
        XCTAssertLessThanOrEqual(retry.frame.maxY, memory.frame.minY)
        capture(app, "photo-error")
        reveal(memory, app: app)
        memory.tap()
        XCTAssertTrue(memory.label.contains("Found my new favorite corner"))
        capture(app, "caption-without-media")
        memory.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 4))
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
        XCTAssertTrue(memory.label.contains("Vanilla latte"))
        capture(app, "photo-restored")
        memory.tap()
        XCTAssertTrue(memory.label.contains("Found my new favorite corner"))
        memory.tap()
        XCTAssertTrue(memory.label.contains("Vanilla latte"))
        XCTAssertFalse(retry.exists)
    }

    @MainActor func testUnavailablePhotoDoesNotOfferRetryToAnotherAccount() {
        let app = launch(state: "revoked", extra: ["--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        next.tap()
        let label = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Photo unavailable")
        ).firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photo unavailable. Retry"].exists)
        XCTAssertFalse(app.images["Vanilla latte photo"].exists)
        capture(app, "photo-no-access")
    }

    @MainActor func testLongCaptionWaitsUntilTheReaderTurnsTheMemory() {
        let app = launch(state: "long", extra: ["--ui-testing-reduce-motion"])
        let next = app.buttons["weeklyPour.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        next.tap()
        let memory = app.buttons["weeklyPour.turnMemory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        let frontHeight = memory.frame.height
        XCTAssertLessThanOrEqual(frontHeight, 300)
        capture(app, "long-name")
        memory.tap()
        XCTAssertTrue(memory.label.contains("by the bookshelf"))
        XCTAssertGreaterThan(memory.frame.height, frontHeight)
        capture(app, "long-caption")
        memory.tap()
        XCTAssertEqual(memory.frame.height, frontHeight, accuracy: 1)
        app.scrollViews.firstMatch.swipeRight()
        XCTAssertTrue(memory.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["weeklyPour.previous"].isHittable)
        app.scrollViews.firstMatch.swipeLeft()
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        XCTAssertFalse(memory.label.contains("by the bookshelf"))
    }

    @MainActor func testFailedWeekAllowsRetryArchiveAndExitAtLargestSize() {
        let app = launch(state: "load-error", extra: ["--ui-testing-accessibility-xxxl", "--ui-testing-reduce-motion"])
        let retry = app.buttons["weeklyPour.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 12))
        capture(app, "load-error")
        let archive = app.buttons["Choose another week"].firstMatch
        reveal(archive, app: app)
        capture(app, "load-options")
        archive.tap()
        XCTAssertTrue(app.navigationBars["Your Weekly Pours"].waitForExistence(timeout: 5))
        capture(app, "archive-accessible")
        app.buttons["Done"].firstMatch.tap()
        reveal(retry, app: app)
        retry.tap()
        let close = app.buttons["weeklyPour.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
        XCTAssertTrue(app.buttons["weeklyPour.invitation"].waitForExistence(timeout: 6))
        capture(app, "invitation-accessible")
    }

    @MainActor private func reveal(_ control: XCUIElement, app: XCUIApplication) {
        for _ in 0..<14 {
            if control.exists && control.isHittable { return }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(control.isHittable)
    }

    @MainActor private func launch(state: String = "full", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-weekly-pour", "--weekly-pour-state=\(state)"] + extra
        app.launch()
        return app
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "WeeklyPour-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "WeeklyPour-\(name)-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
