import XCTest

/// Local, signed-out review. Permissions, posting and photo sync are never invoked.
@MainActor
final class HomeRecipeReviewUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func open(_ sample: String, largest: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reduce-motion", "--ui-testing-home-review=\(sample)"
        ]
        if largest { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 8))
        return app
    }

    private func record(_ name: String, in app: XCUIApplication) {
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
        for _ in 0..<10 {
            if item.exists && item.isHittable { return }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(item.isHittable)
    }

    func testAttachmentLookupStatesDoNotImplyEmptyWhileCheckingAccess() {
        let checking = open("checking")
        XCTAssertTrue(checking.descendants(matching: .any)["Checking recipe access…"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(checking.staticTexts["No accessible recipe attachments."].exists)
        record("attachments-checking", in: checking)
        let failed = open("failed")
        XCTAssertTrue(failed.staticTexts["Recipe attachments could not be loaded."].waitForExistence(timeout: 5))
        XCTAssertFalse(failed.staticTexts["No accessible recipe attachments."].exists)
        record("attachments-failed", in: failed)
        let empty = open("empty")
        XCTAssertTrue(empty.staticTexts["No accessible recipe attachments."].waitForExistence(timeout: 5))
        record("attachments-empty", in: empty)
        let attached = open("attached", largest: true)
        let recipe = attached.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Brown sugar espresso")).firstMatch
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        record("attachments-recipe", in: attached)
    }

    private func checkHeadingInsets(_ title: String, in app: XCUIApplication) {
        let heading = app.staticTexts[title].firstMatch
        let row = app.cells.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.exists)
        XCTAssertGreaterThanOrEqual(heading.frame.minX - row.frame.minX, 12)
        XCTAssertGreaterThanOrEqual(heading.frame.minY - row.frame.minY, 5)
    }

    func testAttachingAnExactVersionAndRestrictedSources() {
        let app = open("permission")
        let confirm = app.buttons["Confirm and attach"].firstMatch
        XCTAssertTrue(app.staticTexts["Version 2"].waitForExistence(timeout: 4))
        record("consent", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        XCTAssertTrue(confirm.isHittable)
        XCTAssertLessThanOrEqual(confirm.frame.maxY, app.frame.maxY + 0.01)
        checkHeadingInsets("Version 2", in: app)
        XCTAssertEqual(app.staticTexts["Current audience"].firstMatch.value as? String, "Friends")
        XCTAssertEqual(app.staticTexts["After posting"].firstMatch.value as? String, "Everyone")
        reveal(confirm, in: app)
        let height = confirm.frame.height
        XCTAssertTrue(app.staticTexts["Version 2"].exists)
        record("consent-action", in: app)
        let restricted = open("restricted")
        XCTAssertTrue(restricted.staticTexts["Version 2"].waitForExistence(timeout: 4))
        let reason = restricted.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Choose Friends")).firstMatch
        reveal(reason, in: restricted)
        record("consent-restricted", in: restricted)
        XCTAssertFalse(restricted.buttons["Confirm and attach"].exists)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testAFriendsPostDoesNotPromiseToNarrowAnAlreadyPublicVersion() {
        let app = open("alreadyPublic")
        let after = app.staticTexts["After posting"].firstMatch
        XCTAssertTrue(after.waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["Current audience"].firstMatch.value as? String, "Everyone")
        XCTAssertEqual(after.value as? String, "Everyone (unchanged)")
        let confirm = app.buttons["Confirm and attach"].firstMatch
        XCTAssertTrue(confirm.isHittable)
        record("consent-existing-public", in: app)
    }

    func testSharedRecipeReferenceAndReuse() {
        let app = open("shared")
        let adapt = app.buttons["Adapt my own recipe"].firstMatch
        XCTAssertTrue(adapt.waitForExistence(timeout: 6))
        record("recipe-shared", in: app)
        checkHeadingInsets("Version 2 · Sam Rivera", in: app)
        reveal(adapt, in: app)
        XCTAssertTrue(app.buttons["Save to my library"].isEnabled)
        let reference = open("reference")
        let saved = reference.buttons["Saved in your library"].firstMatch
        reveal(saved, in: reference)
        XCTAssertFalse(saved.isEnabled)
        XCTAssertFalse(reference.buttons["Adapt my own recipe"].exists)
        record("recipe-reference", in: reference)
    }

    func testUnavailableReferencesAndSignedOutPermission() {
        let missing = open("missing")
        XCTAssertTrue(missing.staticTexts["This version is unavailable. Your parent recipe is unchanged."].waitForExistence(timeout: 4))
        record("recipe-missing", in: missing)
        let shared = open("unavailable")
        XCTAssertTrue(shared.staticTexts["Sign in to open shared recipes."].waitForExistence(timeout: 5))
        XCTAssertFalse(shared.buttons["Make this"].exists)
        record("recipe-signed-out", in: shared)
        let guest = open("guest")
        XCTAssertTrue(guest.staticTexts["Sign in before attaching recipe instructions."].waitForExistence(timeout: 5))
        XCTAssertFalse(guest.buttons["Confirm and attach"].exists)
        record("consent-signed-out", in: guest)
    }

    func testFailedPostAndUnavailablePhotoRemainDistinct() {
        let app = open("failedPost")
        let retry = app.buttons["Retry photo sync"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        record("make-unavailable-photo", in: app)
        XCTAssertTrue(app.staticTexts["Photo unavailable on this device"].exists)
        let draft = app.staticTexts["Your post draft is saved and ready to retry."].firstMatch
        reveal(draft, in: app)
        record("make-post-failed", in: app)
        reveal(app.buttons["Share this make"].firstMatch, in: app)
        record("make-share-again", in: app)
        XCTAssertFalse(app.staticTexts["Post published"].exists)
    }

    func testPublishedStatusIsVisibleWithPrivateNotes() {
        let app = open("published")
        XCTAssertTrue(app.staticTexts["Loved it"].waitForExistence(timeout: 5))
        record("make-published", in: app)
        let published = app.staticTexts["Post published"].firstMatch
        XCTAssertTrue(published.isHittable)
        XCTAssertTrue(app.staticTexts["Private notes stay in your journal."].exists)
        let pressure = app.staticTexts["Pressure"].firstMatch
        reveal(pressure, in: app)
        XCTAssertEqual(pressure.value as? String, "8 bar")
        XCTAssertFalse(app.staticTexts["Hidden measurement"].exists)
        XCTAssertFalse(app.buttons["Share this make"].exists)
    }

    func testComparisonRetainsRecordedValuesForPreparation() {
        let app = open("comparison")
        let menu = app.buttons["Compare with another make"].firstMatch
        reveal(menu, in: app)
        record("make-measured", in: app)
        menu.tap()
        record("comparison-menu", in: app)
        let previous = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "3.5")).firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        previous.tap()
        XCTAssertTrue(app.navigationBars["Compare makes"].waitForExistence(timeout: 5))
        record("make-comparison", in: app)
        let results = app.collectionViews["home.make.comparison"].firstMatch
        XCTAssertTrue(results.exists)
        let measurement = results.staticTexts["Coffee"].firstMatch
        reveal(measurement, in: app)
        XCTAssertEqual(measurement.value as? String, "18.5 g")
        let second = results.staticTexts.matching(NSPredicate(format: "label == %@ AND value == %@", "Yield", "34 g")).firstMatch
        reveal(second, in: app)
        record("make-previous", in: app)
        app.navigationBars.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
    }

    func testVersionsAtLargestText() {
        let app = open("version", largest: true)
        let make = app.buttons["home.recipe.make"].firstMatch
        XCTAssertTrue(app.staticTexts["Your recipe · Version 2"].waitForExistence(timeout: 5))
        record("recipe-large", in: app)
        checkHeadingInsets("Your recipe · Version 2", in: app)
        reveal(make, in: app)
        let height = make.frame.height
        let version = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Version 1")).firstMatch
        reveal(version, in: app)
        version.tap()
        record("recipe-version-large", in: app)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }
}
