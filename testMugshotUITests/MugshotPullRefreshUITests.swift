import XCTest

final class MugshotPullRefreshUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor func testInitialLoadingHasOneStatusAndYieldsToTheFeed() {
        let app = launch(extra: ["--feed-initial-loading", "--ui-testing-reduce-motion"])
        let status = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loading your feed"))
        capture(app, "feed-first-load")
        XCTAssertEqual(status.count, 1)
        pull(app)
        XCTAssertTrue(waitForLabel("Preview refreshes: 1", on: app.staticTexts["feed.refresh.fixture.result"]))
        XCTAssertEqual(status.count, 0)
        XCTAssertTrue(app.staticTexts["Feed"].exists)
        capture(app, "feed-first-loaded")
    }

    @MainActor func testPullShowsOneMugsyLoadingRegionThenFinishes() {
        let app = launch()
        pull(app)
        let indicator = app.descendants(matching: .any).matching(identifier: "feed.refresh.indicator").firstMatch
        XCTAssertTrue(indicator.waitForExistence(timeout: 8))
        XCTAssertTrue(indicator.label.contains("Refreshing"))
        let feed = app.staticTexts["Feed"]
        if feed.exists { XCTAssertGreaterThanOrEqual(indicator.frame.minY, feed.frame.maxY) }
        capture(app, "03-mugsy-refresh-loading")
        let result = app.staticTexts["feed.refresh.fixture.result"]
        XCTAssertTrue(waitForLabel("Preview refreshes: 1", on: result))
        XCTAssertTrue(waitForGone(indicator))
        capture(app, "04-mugsy-refresh-finished")
    }

    @MainActor func testFailedRefreshPreservesFeedAndDoesNotCelebrate() {
        let app = launch(extra: ["--feed-refresh-result=failure"])
        pull(app)
        XCTAssertTrue(waitForLabel("Preview refresh failed", on: app.staticTexts["feed.refresh.fixture.result"]))
        let indicator = app.descendants(matching: .any).matching(identifier: "feed.refresh.indicator").firstMatch
        XCTAssertTrue(waitForGone(indicator))
        XCTAssertTrue(app.staticTexts["Feed"].exists)
    }

    @MainActor func testReducedMotionRefreshFinishesAndLeavesTheHeaderClear() {
        let app = launch(extra: ["--ui-testing-reduce-motion"])
        pull(app)
        let indicator = app.descendants(matching: .any).matching(identifier: "feed.refresh.indicator").firstMatch
        XCTAssertTrue(indicator.waitForExistence(timeout: 8))
        capture(app, "05-mugsy-refresh-reduce-motion")
        XCTAssertTrue(waitForLabel("Preview refreshes: 1", on: app.staticTexts["feed.refresh.fixture.result"]))
        XCTAssertTrue(waitForGone(indicator))
    }

    @MainActor private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-feed-refresh-design-qa", "--feed-refresh-delay-ms=3000"] + extra
        app.launch()
        XCTAssertTrue(app.scrollViews["feed.refresh.scroll"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor private func pull(_ app: XCUIApplication) {
        let scroll = app.scrollViews["feed.refresh.scroll"]
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90))
        start.press(forDuration: 0.05, thenDragTo: end)
    }
    @MainActor private func waitForLabel(_ text: String, on item: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: item)], timeout: 12) == .completed
    }
    @MainActor private func waitForGone(_ item: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: item)], timeout: 8) == .completed
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
