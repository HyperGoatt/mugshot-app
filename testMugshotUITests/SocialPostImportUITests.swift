#if DEBUG && targetEnvironment(simulator)
import XCTest

/// Synthetic, isolated, offline checks for Saved. Native platform access must
/// be evaluated independently on a signed phone with approved material.
@MainActor
final class SocialPostImportUITests: XCTestCase {
    func testSaveCafeInSheet() { checkSheet(recipe: false) }
    func testSaveRecipeInSheet() { checkSheet(recipe: true) }
    func testRepeatWithAnOlderDuplicateTagShowsOneVerifiedAddress() {
        checkSheet(recipe: false, repeatShare: true)
    }
    func testRepeatRecipeIsReviewableAndSavesInTheSheet() {
        checkSheet(recipe: true, repeatShare: true)
    }

    private func launchSheet(_ flags: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let id = UUID().uuidString
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-home-guest", "--ui-testing-reduce-motion",
                               "--ui-testing-recipe-library=" + id, "--ui-testing-recipe-inbox=" + id,
                               "--ui-testing-sheet-import"]
        app.launchArguments += flags
        app.launch()
        return app
    }

    func testTwoBranchesRequireAnAddressChoiceWithoutTyping() {
        let app = launchSheet(["--ui-testing-sheet-branches"])
        let options = app.buttons.matching(identifier: "social.placeOption")
        XCTAssertTrue(options.element(boundBy: 1).waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["social.saveFinds"].exists)
        XCTAssertFalse(app.textFields["social.placeQuery"].exists)
        XCTAssertFalse(app.buttons["Search Maps"].exists)
        options.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["social.sheetAddress"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["social.sheetAddress"].label.contains("22 Park Road"))
        XCTAssertEqual(app.buttons["social.saveFinds"].label, "Save to Want to Try")
        XCTAssertFalse(app.staticTexts["social.issue"].exists)
    }

    func testAnUnverifiedAddressKeepsThePostWithoutASearchPrompt() {
        let app = launchSheet(["--ui-testing-sheet-no-address"])
        XCTAssertTrue(app.buttons["social.keepReview"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["social.saveFinds"].exists)
        XCTAssertFalse(app.buttons["social.authorizeLookup"].exists)
        XCTAssertFalse(app.textFields["social.placeQuery"].exists)
        XCTAssertFalse(app.buttons["social.placeDetails"].exists)
        XCTAssertFalse(app.staticTexts["social.issue"].exists)
    }

    private func checkSheet(recipe: Bool, repeatShare: Bool = false) {
        var flags = recipe ? ["--ui-testing-sheet-recipe"] : []
        if repeatShare {
            flags.append("--ui-testing-sheet-repeat")
            if !recipe { flags.append("--ui-testing-sheet-legacy-pin") }
        }
        let app = launchSheet(flags)
        let save = app.buttons["social.saveFinds"]
        XCTAssertTrue(save.waitForExistence(timeout: 12))
        XCTAssertEqual(save.label, recipe ? "Save to Recipes" : "Save to Want to Try")
        XCTAssertFalse(app.staticTexts["Already in Saved"].exists)
        XCTAssertEqual(app.buttons["social.undo"].exists, !repeatShare)
        let detail = recipe ? "15 ml" : "102 Oak Lane, Albany, NY 12203"
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", detail)).firstMatch.exists)
        if !recipe {
            XCTAssertEqual(app.staticTexts["social.title"].label, "Copper Finch Coffee")
            XCTAssertFalse(app.textFields["social.placeQuery"].exists)
            XCTAssertFalse(app.buttons["social.authorizeLookup"].exists)
            XCTAssertFalse(app.buttons["social.changeAddress"].exists)
            XCTAssertFalse(app.buttons["Search Maps"].exists)
            XCTAssertEqual(app.staticTexts.matching(identifier: "social.sheetAddress").count, 1)
            XCTAssertFalse(app.staticTexts["2 cafes to try"].exists)
            XCTAssertFalse(app.staticTexts["social.issue"].exists)
        }
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = recipe ? "Recipe sheet" : "Cafe sheet"
        capture.lifetime = .keepAlways
        add(capture)
        save.tap()
        if recipe {
            XCTAssertEqual(app.staticTexts["social.title"].label, "Ready for Mugshot")
        } else {
            XCTAssertTrue(app.staticTexts["social.title"].waitForNonExistence(timeout: 2))
        }
        let name = recipe ? "Maple oat latte" : "Copper Finch Coffee"
        let notice = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Saved privately' AND label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        let receipt = XCTAttachment(screenshot: app.screenshot())
        receipt.name = "Saved receipt"
        receipt.lifetime = .keepAlways
        add(receipt)
    }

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
