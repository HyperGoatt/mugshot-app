#if DEBUG && targetEnvironment(simulator)
import XCTest

/// Synthetic, isolated, offline checks for Saved. Native platform access must
/// be evaluated independently on a signed phone with approved material.
@MainActor
final class SocialPostImportUITests: XCTestCase {
    func testCompletedCheckNeverLeavesAReadingRowInSavedLinks() {
        continueAfterFailure = false
        let id = UUID().uuidString
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-home-guest", "--ui-testing-reduce-motion",
                               "--ui-testing-empty-post-preview", "--ui-testing-recipe-library=" + id,
                               "--ui-testing-recipe-inbox=" + id]
        app.launch()
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let control = element(id)
            XCTAssertTrue(control.waitForExistence(timeout: 12), id, file: file, line: line)
            control.tap()
        }
        tap("mugshot.tab.saved")
        tap("saved.import")
        tap("social.paste")
        element("social.paste").typeText("https://www.tiktok.com/t/EXAMPLE/")
        tap("social.check")
        tap("social.checkPreview")
        XCTAssertTrue(app.staticTexts["Saved links"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["TikTok · Link"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Checking this post…"].exists)
        XCTAssertTrue(element("social.reviewPost").exists)
        tap("social.reviewPost")
        tap("social.checkPreview")
        XCTAssertTrue(app.staticTexts["TikTok · Link"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["Checking this post…"].exists)
    }

    func testCheckRequiresStartAndCanEndWithoutLosingCounts() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-mugsy-reminders", "--ui-testing-reduce-motion",
                               "--ui-testing-share-check=" + UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 12))
        let check = app.descendants(matching: .any)["social.checkSettings"].firstMatch
        for _ in 0..<8 where !check.isHittable { app.swipeUp() }
        XCTAssertTrue(check.isHittable)
        check.tap()
        let start = app.buttons["social.checkBegin"]
        let finish = app.buttons["social.checkFinish"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertFalse(finish.exists)
        start.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 6))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Temporary share check"
        image.lifetime = .keepAlways
        add(image)
        finish.tap()
        XCTAssertTrue(app.staticTexts["Normal sharing is back on"].waitForExistence(timeout: 5))
        let clear = app.buttons["social.checkClear"]
        for _ in 0..<4 where !clear.isHittable { app.swipeUp() }
        clear.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Clear checks", "social.checkClear")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }

    func testPastedPostReopensPrivatelyAfterRestart() {
        continueAfterFailure = false
        let id = UUID().uuidString
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-home-guest", "--ui-testing-reduce-motion",
                               "--ui-testing-recipe-library=" + id, "--ui-testing-recipe-inbox=" + id]
        app.launch()
        func item(_ key: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: key).firstMatch
        }
        func tap(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
            let element = item(key)
            XCTAssertTrue(element.waitForExistence(timeout: 12), key, file: file, line: line)
            element.tap()
        }
        tap("mugshot.tab.saved")
        tap("saved.import")
        tap("social.paste")
        item("social.paste").typeText("https://www.instagram.com/reel/DEMO0000/?igsh=unused")
        tap("social.check")
        XCTAssertTrue(item("social.checkPreview").waitForExistence(timeout: 5))
        XCTAssertEqual(item("social.checkPreview").label, "Save when ready")
        XCTAssertTrue(item("social.more").exists)
        XCTAssertFalse(item("social.addRecipe").exists)
        let post = XCTAttachment(screenshot: app.screenshot())
        post.name = "Check a shared link"
        post.lifetime = .keepAlways
        add(post)
        tap("social.keep")
        XCTAssertTrue(item("social.receipt").waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tap("mugshot.tab.saved")
        tap("social.inbox")
        XCTAssertTrue(app.staticTexts["Saved links"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Instagram · Link"].exists)
        let history = XCTAttachment(screenshot: app.screenshot())
        history.name = "Imports · Recovered link"
        history.lifetime = .keepAlways
        add(history)
        tap("social.paste")
        item("social.paste").typeText("https://www.instagram.com/reel/DEMO0000/\nMaple Latte\n2 shots espresso\n15 ml maple syrup\nStir over ice.")
        tap("social.check")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "15 ml")).firstMatch.waitForExistence(timeout: 6))
        tap("social.save")
        XCTAssertTrue(item("social.receipt").waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        tap("mugshot.tab.saved")
        tap("saved.recipes")
        let latte = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Maple Latte"))
        XCTAssertTrue(latte.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(latte.count, 1)
        XCTAssertFalse(item("social.inbox").exists)
        app.terminate()
        app.launch()
        tap("mugshot.tab.saved")
        tap("saved.import")
        XCTAssertTrue(app.staticTexts["Recently saved"].waitForExistence(timeout: 8))
        let completed = XCTAttachment(screenshot: app.screenshot())
        completed.name = "Imports · Completed recipe"
        completed.lifetime = .keepAlways
        add(completed)
        tap("social.openRecipe")
        XCTAssertTrue(app.staticTexts["Maple Latte"].firstMatch.waitForExistence(timeout: 8))
    }
}
#endif
