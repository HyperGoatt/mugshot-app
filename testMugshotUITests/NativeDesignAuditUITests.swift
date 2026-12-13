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
