import XCTest

@MainActor
final class MugshotContrastUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "contrast-" + name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "contrast-" + name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func check(_ name: String, in app: XCUIApplication, scroll: XCUIElement? = nil) throws {
        // The system audits prefetched SwiftUI text against pixels beyond
        // its scroll view. Require a second audit of each such label after
        // bringing that exact element fully inside the viewport.
        let viewport = scroll?.frame ?? app.frame
        var previous: XCUIElementSnapshot?
        var distance: CGFloat = 0
        for pass in 0...5 {
            let screen = pass == 0 ? name : "\(name)-scroll-\(pass)"
            capture(screen, in: app)
            var clipped: [XCUIElement] = []
            try app.performAccessibilityAudit(for: [.contrast]) { issue in
                guard let text = issue.element, let scroll, text.elementType == .staticText,
                      !text.label.isEmpty else { return false }
                let frame = text.frame
                // Off the top, verify this label was fully visible in the
                // preceding audit, using the measured change in position.
                if frame.maxY <= viewport.minY, let previous {
                    let priorFrame = frame.offsetBy(dx: 0, dy: distance)
                    return viewport.contains(priorFrame) &&
                        self.containsLabel(text.label, at: priorFrame, in: previous)
                }
                guard frame.maxY > viewport.maxY else { return false }
                let matches = scroll.staticTexts.matching(NSPredicate(format: "label == %@", text.label))
                guard let original = matches.allElementsBoundByAccessibilityElement.first(where: {
                    abs($0.frame.minY - frame.minY) < 1 && abs($0.frame.minX - frame.minX) < 1
                }) else { return false }
                let detail = XCTAttachment(string: "\(text.label) at \(frame) is cut by \(viewport)")
                detail.name = "\(screen)-check-after-scroll"
                detail.lifetime = .keepAlways
                self.add(detail)
                clipped.append(original)
                return true
            }
            guard let reference = clipped.first, let scroll else { return }
            previous = try scroll.snapshot()
            let before = reference.frame.minY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.75))
            let end = start.withOffset(CGVector(dx: 0, dy: -min(310, viewport.height * 0.42)))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
            distance = before - reference.frame.minY
            XCTAssertGreaterThan(distance, 0)
            for label in clipped {
                XCTAssertTrue(label.exists)
                XCTAssertTrue(viewport.contains(label.frame), "\(label.label) is still clipped at \(label.frame)")
            }
        }
        XCTFail("Unverified contrast at the bottom of \(name)")
    }

    private func containsLabel(_ label: String, at frame: CGRect, in node: XCUIElementSnapshot) -> Bool {
        if node.elementType == .staticText, node.label == label,
           abs(node.frame.minY - frame.minY) < 1, abs(node.frame.minX - frame.minX) < 1 {
            return true
        }
        return node.children.contains { containsLabel(label, at: frame, in: $0) }
    }

    func testSimultaneousNoticesLeaveTheActiveTabUsable() {
        for large in [true, false] {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-testing", "--ui-testing-reset", "--ui-testing-offline-session",
                "--ui-testing-reduce-motion", "--ui-testing-notice-examples"
            ]
            if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
            app.launch()
            let retry = app.buttons["Try again"].firstMatch
            let review = app.buttons["Review"].firstMatch
            let feed = app.staticTexts["mugshot.screen.title.feed"].firstMatch
            let journal = app.buttons["mugshot.tab.journal"]
            XCTAssertTrue(retry.waitForExistence(timeout: 8))
            let suffix = large ? "-large" : ""
            capture("notices" + suffix, in: app)
            XCTAssertTrue(feed.isHittable)
            XCTAssertTrue(journal.isHittable)
            XCTAssertLessThan(feed.frame.midY, app.frame.maxY * 0.55)
            XCTAssertTrue(retry.isHittable)
            XCTAssertGreaterThanOrEqual(retry.frame.height + 0.001, 44)
            let notices = app.scrollViews["mugshot.statusNotices"].firstMatch
            if large {
                let details = app.buttons["mugsy.destination.details"]
                XCTAssertTrue(details.isHittable)
                details.tap()
                let explanation = app.alerts["Reminder unavailable"]
                XCTAssertTrue(explanation.waitForExistence(timeout: 5))
                XCTAssertTrue(explanation.staticTexts["Reconnect to open this reminder. Your journal is still here."].exists)
                capture("reminder-explanation", in: app)
                explanation.buttons["Close"].tap()
                XCTAssertTrue(retry.isHittable)
            }
            XCTAssertTrue(notices.exists)
            if notices.exists {
                XCTAssertLessThanOrEqual(notices.frame.maxY, feed.frame.minY)
                for _ in 0..<5 where !review.isHittable || review.frame.maxY > notices.frame.maxY + 1 {
                    notices.swipeUp(velocity: .slow)
                }
                capture("notices-review" + suffix, in: app)
                XCTAssertLessThanOrEqual(review.frame.maxY, notices.frame.maxY + 1)
                XCTAssertTrue(feed.isHittable)
            }
            XCTAssertTrue(review.isHittable)
            if large {
                let notice = review.value as? String
                XCTAssertTrue(notice?.contains("Content hidden") == true)
                XCTAssertTrue(notice?.contains("1 more active decision") == true)
            }
            XCTAssertGreaterThanOrEqual(review.frame.height + 0.001, 44)
            if journal.isHittable {
                journal.tap()
                XCTAssertTrue(journal.isSelected)
                XCTAssertTrue(review.isHittable)
                capture("notices-journal" + suffix, in: app)

                // The test-only callback removes just the reminder. The
                // tab below it and the unrelated session notice must remain.
                for _ in 0..<4 where !retry.isHittable || retry.frame.minY < notices.frame.minY + 12 {
                    // Keep the entire drag inside this short scroll view.
                    // A screen-length swipe can miss it on compact phones.
                    let start = notices.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.32))
                    let end = notices.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.83))
                    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
                    XCTAssertFalse(app.alerts.firstMatch.exists)
                    XCTAssertTrue(retry.exists, "Scrolling must not retry a reminder")
                }
                capture("notices-return" + suffix, in: app)
                XCTAssertTrue(retry.isHittable)
                XCTAssertGreaterThanOrEqual(retry.frame.minY, notices.frame.minY)
                XCTAssertLessThanOrEqual(retry.frame.maxY, notices.frame.maxY)
                retry.tap()
                XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
                XCTAssertTrue(app.buttons["sessionUnavailableBanner.retry"].isHittable)
                XCTAssertTrue(journal.isSelected)
                let journalTitle = app.staticTexts["mugshot.screen.title.journal"].firstMatch
                XCTAssertTrue(journalTitle.isHittable)
                XCTAssertGreaterThanOrEqual(journalTitle.frame.minY, notices.frame.maxY - 1)
                capture("notices-cleared" + suffix, in: app)
            }
            app.terminate()
        }
    }

    func testSessionRetryAndActiveTabStayReachable() throws {
        for large in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-offline-session",
                                   "--ui-testing-reduce-motion"]
            if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
            app.launch()
            let retry = app.buttons["Retry"].firstMatch
            XCTAssertTrue(retry.waitForExistence(timeout: 8))
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = large ? "session-large" : "session-offline"
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertTrue(retry.isHittable)
            XCTAssertGreaterThanOrEqual(retry.frame.width, 44)
            XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
            XCTAssertTrue(app.buttons["mugshot.tab.add"].isHittable)
            XCTAssertLessThan(retry.frame.maxY, app.frame.maxY * 0.55)
            let feed = app.staticTexts["mugshot.screen.title.feed"]
            XCTAssertTrue(feed.isHittable)
            XCTAssertGreaterThanOrEqual(feed.frame.minY, retry.frame.maxY)
            if large {
                let details = app.buttons["sessionUnavailableBanner.details"].firstMatch
                XCTAssertTrue(details.isHittable)
                XCTAssertGreaterThanOrEqual(details.frame.height, 44)
                details.tap()
                let alert = app.alerts.firstMatch
                XCTAssertTrue(alert.waitForExistence(timeout: 5))
                XCTAssertTrue(alert.staticTexts.matching(
                    NSPredicate(format: "label CONTAINS %@", "Your local journal is still safe on this device.")
                ).firstMatch.exists)
                capture("session-details", in: app)
                alert.buttons["Close"].tap()
                XCTAssertTrue(retry.isHittable)
            }
            app.terminate()
        }
    }

    func testJournalProvidesOneLabelForEachChoice() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated",
                               "--ui-testing-reduce-motion", "--journal-without-photo"]
        app.launch()
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(journal.waitForExistence(timeout: 8))
        journal.tap()
        XCTAssertTrue(app.staticTexts["Honey oat cortado"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(journal.isSelected)
        let place = app.buttons["journal.cafe.00000000-0000-4000-8010-000000000101"]
        let placeName = "Harborlight Coffee Roasters"
        XCTAssertEqual(place.label, placeName)
        XCTAssertEqual(place.value as? String, "San Francisco, CA")
        let image = app.buttons["No sip photo"].firstMatch
        XCTAssertTrue(image.isHittable)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Cozy Coffee Ritual")).firstMatch.exists)
        // Check the first memory's accessibility tree. Include the audience,
        // missing image and caption before the social actions. The cafe's
        // text child can repeat the title of its parent button.
        let order = [
            "Audience, Private", "Mugshot score 4.8 out of 5", "No sip photo",
            "Honey oat cortado", placeName, "Bright, balanced, and worth the walk.",
            "Like, 0 likes", "Comment, 0 comments", "Open sip"
        ]
        // A flat descendants query lists all card footers before nested
        // content. Follow each group in the first card's own tree instead.
        func orderedLabels(_ node: XCUIElementSnapshot) -> [String] {
            if order.contains(node.label) { return [node.label] }
            return node.children.flatMap { orderedLabels($0) }
        }
        let card = app.otherElements["feed.localVisitCard.00000000-0000-4000-8010-000000000201"]
        XCTAssertEqual(orderedLabels(try card.snapshot()), order)
        image.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sip.detail.screen"].firstMatch.waitForExistence(timeout: 6))
        let detailPlace = app.buttons["sip.detail.cafe"].firstMatch
        XCTAssertEqual(detailPlace.label, placeName)
        XCTAssertEqual(detailPlace.value as? String, "San Francisco, CA")
    }

    func testSignInAndRecoveryContrast() throws {
        for route in ["signIn", "password"] {
            let app = XCUIApplication()
            app.launchArguments = [
                "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
                "--ui-testing-entry=" + route
            ]
            app.launch()
            XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 6))
            if route == "signIn" {
                XCTAssertEqual(app.textFields.firstMatch.label, "Email")
                XCTAssertFalse(app.links["you@example.com"].exists)
                XCTAssertFalse(app.buttons["Sign in"].firstMatch.isEnabled)
            } else {
                XCTAssertFalse(app.buttons["Update password"].isEnabled)
            }
            try check("entry-" + route, in: app, scroll: app.scrollViews.firstMatch)
            app.terminate()
        }
    }

    func testMemoryAndLogContrast() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--saved-audit-scenario=populated",
                               "--ui-testing-reduce-motion", "--journal-without-photo"]
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.journal"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.saved"].waitForExistence(timeout: 6))
        let dock = app.buttons["mugshot.tab.add"]
        XCTAssertLessThanOrEqual(app.scrollViews["saved.cafeLibrary.scroll"].frame.maxY, dock.frame.minY)
        try check("saved", in: app, scroll: app.scrollViews["saved.cafeLibrary.scroll"])
        app.buttons["mugshot.tab.journal"].tap()
        XCTAssertTrue(app.staticTexts["Honey oat cortado"].firstMatch.waitForExistence(timeout: 6))
        let journal = app.scrollViews.containing(.staticText, identifier: "mugshot.screen.title.journal").firstMatch
        XCTAssertLessThanOrEqual(journal.frame.maxY, dock.frame.minY)
        try check("journal", in: app, scroll: journal)
        app.buttons["mugshot.tab.feed"].tap()
        XCTAssertTrue(app.staticTexts["mugshot.screen.title.feed"].waitForExistence(timeout: 6))
        XCTAssertLessThanOrEqual(app.scrollViews["feed.refresh.scroll"].frame.maxY, dock.frame.minY)
        try check("feed", in: app, scroll: app.scrollViews["feed.refresh.scroll"])
        app.buttons["mugshot.tab.add"].tap()
        XCTAssertTrue(app.buttons["logASipV3.photoFallback.missed"].waitForExistence(timeout: 5))
        try check("cafe", in: app)
        app.buttons["logASipV3.context.home"].tap()
        XCTAssertTrue(app.buttons["logASipV3.home.quickLog"].waitForExistence(timeout: 5))
        try check("home", in: app)
    }
}
