import XCTest

/// Signed-out, local preparation and library checks. The private receipt
/// may open review, but these tests never submit a shared post.
@MainActor
final class MugshotHomeDesignUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(large: Bool = false, guestWorkspace: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            // Keep coverage of the distribution route and the advanced brew tools.
            "-MugshotRoadmap.homeRecipes.v1", "YES", "-MugshotRoadmap.recipeLibrary.v1", "NO"
        ]
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        if guestWorkspace { app.launchArguments.append("--ui-testing-home-guest") }
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.add"].waitForExistence(timeout: 10))
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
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
        for _ in 0..<12 {
            if item.exists && item.isHittable {
                // An element clipped by an inset may still be reported as
                // hittable. Tap only after the center is above the footer.
                let footer = app.buttons["logASipV3.primaryAction"].firstMatch
                if item.identifier == "logASipV3.primaryAction" || !footer.exists || !footer.isHittable
                    || item.frame.midY < footer.frame.minY - 8 { return }
            }
            if item.exists && item.frame.midY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        capture("unreachable", in: app)
        XCTFail("Could not reach \(item)")
    }

    private func setup(_ app: XCUIApplication) {
        app.buttons["mugshot.tab.add"].tap()
        let home = app.buttons["logASipV3.context.home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 6))
        home.tap()
        XCTAssertTrue(app.staticTexts["Start your Home sip"].waitForExistence(timeout: 6))
    }

    private func method(_ app: XCUIApplication, large: Bool = false) {
        setup(app)
        let methods = app.buttons["logASipV3.home.chooseMethod"].firstMatch
        reveal(methods, in: app)
        methods.tap()
        let espresso = app.buttons["logASipV3.home.method.espresso"].firstMatch
        XCTAssertTrue(espresso.waitForExistence(timeout: 6))
        capture(large ? "methods-large" : "methods", in: app)
        reveal(espresso, in: app)
        espresso.tap()
        XCTAssertTrue(app.buttons["Change"].firstMatch.waitForExistence(timeout: 5))
        capture(large ? "method-selected-large" : "method-selected", in: app)
    }

    // MARK: - Finding and starting a recipe

    func testHomeRecipeFilterIsReachableAndCancellationKeepsSetup() {
        let app = launch()
        setup(app)
        let recipes = app.buttons["logASipV3.home.chooseRecipe"].firstMatch
        reveal(recipes, in: app)
        recipes.tap()
        let coffee = app.buttons["Coffee"].firstMatch
        XCTAssertTrue(coffee.waitForExistence(timeout: 7))
        capture("home-recipes", in: app)
        let height = coffee.frame.height
        coffee.tap()
        let search = app.textFields.firstMatch
        search.tap()
        search.typeText("unavailablecoffee")
        capture("home-recipe-search", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(recipes.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testOtherMethodFamilyAndNoMatches() {
        let app = launch()
        setup(app)
        let choose = app.buttons["logASipV3.home.chooseMethod"].firstMatch
        reveal(choose, in: app)
        choose.tap()
        let tea = app.buttons["Matcha & tea"].firstMatch
        XCTAssertTrue(tea.waitForExistence(timeout: 5))
        let height = tea.frame.height
        tea.tap()
        capture("methods-tea", in: app)
        let other = app.buttons["Other"].firstMatch
        other.tap()
        capture("methods-other", in: app)
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("unavailablemethod")
        capture("methods-no-match", in: app)
        XCTAssertTrue(app.staticTexts["No matching methods"].firstMatch.exists)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testQuickRecipeCanCancelWithoutStartingAMake() {
        let app = launch()
        setup(app)
        let create = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Create a recipe")).firstMatch
        reveal(create, in: app)
        create.tap()
        let save = app.navigationBars.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        capture("quick-recipe", in: app)
        let name = app.textFields["Recipe name"].firstMatch
        name.tap()
        name.typeText("Cinnamon and orange blossom syrup")
        XCTAssertTrue(save.isEnabled)
        capture("quick-recipe-named", in: app)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Start optional timer"].firstMatch.exists)
    }

    // MARK: - Private makes in Journal

    func testRecentPrivateMakeOpensFromJournal() throws {
        try checkRecentMake(large: false)
    }

    func testRecentPrivateMakeAtAccessibilitySize() throws {
        try checkRecentMake(large: true)
    }

    func testMissingMakeCannotBecomeADraftInAnotherWorkspace() throws {
        // The ordinary fixture has a local user and no authenticated
        // session. The Home destination consequently sees a guest workspace.
        try checkRecentMake(large: false, sameWorkspace: false)
    }

    private func checkRecentMake(large: Bool, sameWorkspace: Bool = true) throws {
        let app = launch(large: large, guestWorkspace: sameWorkspace)
        setup(app)
        let quick = app.buttons["logASipV3.home.quickLog"].firstMatch
        // Both actions scroll with the form at accessibility sizes.
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        for _ in 0..<6 where !quick.isHittable || quick.frame.maxY > app.frame.maxY {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(quick.isHittable)
        quick.tap()
        let savedName = large ? "Cinnamon honey oat flat white" : "Cardamom cortado"
        let name = sameWorkspace ? savedName : "Orange latte \(UUID().uuidString.prefix(6))"
        let field = app.textFields["logASipV3.drinkName"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        reveal(field, in: app)
        field.tap()
        field.typeText(name)
        XCTAssertEqual(field.value as? String, name)
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        let primary = app.buttons["logASipV3.primaryAction"].firstMatch
        reveal(primary, in: app)
        primary.tap()
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 5))
        reveal(primary, in: app)
        primary.tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 6))
        reveal(primary, in: app)
        primary.tap()
        let journal = app.buttons["mugshot.tab.journal"]
        XCTAssertTrue(journal.waitForExistence(timeout: 5))
        journal.tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.buttons["Open your profile"].firstMatch.value as? String, "0 sip posts  ·  0 cafes")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        // A sliver of the privacy label can already count as hittable.
        // Require the entire make, including its rating, above the dock.
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where row.frame.maxY > journal.frame.minY - 4 {
            let excess = row.frame.maxY - journal.frame.minY
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.75))
            let end = start.withOffset(CGVector(dx: 0, dy: -min(app.frame.height * 0.5, excess + 32)))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.18)
        }
        XCTAssertTrue(row.isHittable)
        XCTAssertGreaterThanOrEqual(row.frame.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(row.frame.maxY, journal.frame.minY)
        if sameWorkspace { capture(large ? "journal-make-large" : "journal-make", in: app) }
        XCTAssertTrue(row.label.contains("Home"))
        XCTAssertTrue(row.label.contains("Private"))
        XCTAssertTrue(row.label.contains("Unrated"))
        XCTAssertGreaterThanOrEqual(row.frame.height, 44)
        XCTAssertLessThanOrEqual(row.frame.maxX, app.frame.maxX)
        try app.performAccessibilityAudit(for: [.textClipped, .hitRegion, .sufficientElementDescription])
        row.tap()
        let detailBar = app.navigationBars["My make"].firstMatch
        XCTAssertTrue(detailBar.waitForExistence(timeout: 6))
        if sameWorkspace {
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
            XCTAssertTrue(app.staticTexts["Saved privately"].firstMatch.exists)
            capture(large ? "journal-open-make-large" : "journal-open-make", in: app)
        } else {
            XCTAssertTrue(app.staticTexts["Make unavailable"].firstMatch.exists)
            XCTAssertFalse(app.staticTexts[name].firstMatch.exists)
            XCTAssertFalse(app.buttons["Share this make"].firstMatch.exists)
            capture("journal-make-unavailable", in: app)
        }
        detailBar.buttons.firstMatch.tap()
        let home = app.navigationBars["Home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 6))
        if !sameWorkspace {
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.exists)
        }
        home.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recent sips"].waitForExistence(timeout: 6))
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Private"))
        XCTAssertTrue(journal.isSelected)
    }

    // MARK: - Quick logging and preparation

    func testQuickLogOptionalDetailsKeepTheDrinkWhenCollapsed() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-seed-home-quick-name"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["mugshot.tab.add"].waitForExistence(timeout: 10))
        setup(app)
        app.buttons["logASipV3.home.quickLog"].tap()
        let detail = app.buttons["Add what I remember"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 6))
        reveal(detail, in: app)
        let height = detail.frame.height
        let duration = app.textFields["Time (seconds)"].firstMatch
        XCTAssertFalse(duration.exists)
        capture("quick-details-closed", in: app)
        detail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: -21)).tap()
        XCTAssertTrue(duration.waitForExistence(timeout: 4))
        capture("quick-details-open", in: app)
        reveal(detail, in: app)
        detail.tap()
        XCTAssertTrue(duration.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textFields["logASipV3.drinkName"].firstMatch.value as? String, "Afternoon matcha")
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testMethodAdjustmentAndOptionalActuals() {
        let app = launch()
        method(app)
        let changeHeight = app.buttons["Change"].firstMatch.frame.height
        let adjust = app.buttons["Adjust today’s setup"].firstMatch
        reveal(adjust, in: app)
        adjust.tap()
        let done = app.navigationBars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 6))
        capture("todays-setup", in: app)
        done.tap()
        let primary = app.buttons["logASipV3.primaryAction"].firstMatch
        XCTAssertTrue(primary.waitForExistence(timeout: 6))
        primary.tap()
        let timer = app.buttons["Start optional timer"].firstMatch
        XCTAssertTrue(timer.waitForExistence(timeout: 6))
        capture("espresso-brew", in: app)
        reveal(timer, in: app)
        timer.tap()
        let running = app.buttons["Timer running"].firstMatch
        XCTAssertTrue(running.waitForExistence(timeout: 4))
        XCTAssertFalse(timer.exists)
        capture("timer-running", in: app)
        let skip = app.buttons["Skip guidance"].firstMatch
        reveal(skip, in: app)
        let skipHeight = skip.frame.height
        capture("espresso-timer", in: app)
        primary.tap()
        XCTAssertTrue(app.navigationBars["Anything different?"].waitForExistence(timeout: 5))
        capture("brew-actuals", in: app)
        let optional = app.buttons["Skip changes"].firstMatch
        reveal(optional, in: app)
        optional.tap()
        let name = app.textFields["logASipV3.drinkName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertEqual(name.value as? String, "Espresso")
        capture("brew-capture", in: app)
        let changes = app.buttons["Add or edit changes"].firstMatch
        reveal(changes, in: app)
        XCTAssertGreaterThanOrEqual(changes.frame.height + 0.001, 44)
        primary.tap()
        XCTAssertTrue(app.staticTexts["How was the sip?"].firstMatch.waitForExistence(timeout: 5))
        primary.tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Unrated"].firstMatch.exists)
        capture("brew-saved", in: app)
        let share = app.buttons["Share"].firstMatch
        reveal(share, in: app)
        let sharing = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "Share opens a separate post"
        )).firstMatch
        XCTAssertTrue(sharing.waitForExistence(timeout: 4))
        XCTAssertTrue(sharing.label.contains("notes stay private"))
        capture("brew-next", in: app)
        share.tap()
        XCTAssertTrue(app.staticTexts["Review Mugshot"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["logASipV3.visibility.audience.friends"].isSelected)
        XCTAssertFalse(app.buttons["logASipV3.visibility.audience.private"].isEnabled)
        XCTAssertTrue(app.buttons["logASipV3.visibility.audience.everyone"].isEnabled)
        XCTAssertFalse(app.buttons["logASipV3.primaryAction"].isEnabled)
        capture("brew-share-review", in: app)
        let back = app.buttons["Back to saved sip"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertGreaterThanOrEqual(changeHeight + 0.001, 44)
        XCTAssertGreaterThanOrEqual(skipHeight + 0.001, 44)
    }

    func testChangeMethodAtLargestText() {
        let app = launch(large: true)
        method(app, large: true)
        let change = app.buttons["Change"].firstMatch
        reveal(change, in: app)
        capture("method-change-large", in: app)
        change.tap()
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        cancel.tap()
        let start = app.buttons["logASipV3.primaryAction"].firstMatch
        reveal(start, in: app)
        capture("method-start-large", in: app)
        start.tap()
        XCTAssertTrue(app.buttons["Start optional timer"].firstMatch.waitForExistence(timeout: 5))
        capture("espresso-brew-large", in: app)
        let exit = app.buttons["Save draft and exit"].firstMatch
        reveal(exit, in: app)
        capture("espresso-exit-large", in: app)
        XCTAssertGreaterThanOrEqual(exit.frame.height + 0.001, 44)
    }

    private func openLibrary(in app: XCUIApplication) {
        app.buttons["mugshot.tab.journal"].firstMatch.tap()
        let home = app.buttons["Home"].firstMatch
        reveal(home, in: app)
        home.tap()
        let workspace = app.buttons["Open Home"].firstMatch
        reveal(workspace, in: app)
        workspace.tap()
        let makes = app.buttons["My makes"].firstMatch
        XCTAssertTrue(makes.waitForExistence(timeout: 6))
        makes.tap()
    }

    func testBlankMakeCancelAndNamedMakeRecovery() {
        let app = launch()
        openLibrary(in: app)
        let create = app.navigationBars.buttons["Log a make"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        create.tap()
        let field = app.textFields["home.log.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        capture("blank-make", in: app)
        cancel.tap()
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Unfinished make"].exists)
        create.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        let name = "Window seat cortado \(UUID().uuidString.prefix(4))"
        field.tap()
        field.typeText(name)
        cancel.tap()
        let keep = app.buttons["Keep draft"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        capture("make-keep", in: app)
        keep.tap()
        let resume = app.buttons[name].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
        reveal(resume, in: app)
        resume.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, name)
        capture("make-restored", in: app)
        cancel.tap()
        let discard = app.buttons["Discard draft"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(resume.exists)
    }

    // MARK: - Library, editing and corrections

    func testLibrarySearchClearsFilters() {
        let app = launch()
        openLibrary(in: app)
        app.buttons["Recipes"].firstMatch.tap()
        let component = app.buttons["Components"].firstMatch
        XCTAssertTrue(component.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(component.frame.height + 0.001, 44)
        component.tap()
        let search = app.textFields["Search recipes"].firstMatch
        search.tap()
        search.typeText("nonexistent111")
        XCTAssertTrue(app.staticTexts["No matching recipes"].firstMatch.waitForExistence(timeout: 5))
        capture("library-no-match", in: app)
        search.typeText("\n")
        let clear = app.buttons["Clear filters"].firstMatch
        reveal(clear, in: app)
        clear.tap()
        XCTAssertTrue(app.buttons["All"].firstMatch.isSelected)
        XCTAssertFalse(clear.exists)
        capture("library-cleared", in: app)
    }

    func testLibraryMakesTemplatesAndEditing() {
        let app = launch()
        openLibrary(in: app)
        capture("library-makes", in: app)
        let recipes = app.buttons["Recipes"].firstMatch
        let height = recipes.frame.height
        recipes.tap()
        let create = app.navigationBars.buttons["New recipe"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        capture("library-recipes", in: app)
        create.tap()
        let preparation = app.buttons["home.recipe.template.preparation"].firstMatch
        XCTAssertTrue(preparation.waitForExistence(timeout: 6))
        capture("templates", in: app)
        preparation.tap()
        let save = app.buttons["home.recipe.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 7))
        XCTAssertFalse(save.isEnabled)
        capture("recipe-edit", in: app)
        let name = app.textFields["home.recipe.name"].firstMatch
        name.tap()
        name.typeText("Brown sugar and toasted sesame oat cortado")
        XCTAssertTrue(save.isEnabled)
        capture("recipe-typing", in: app)
        save.tap()
        XCTAssertTrue(app.buttons["home.recipe.make"].firstMatch.waitForExistence(timeout: 7))
        capture("recipe-open", in: app)
        app.swipeUp()
        capture("recipe-detail", in: app)
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
    }

    func testRecipeValidationIsVisibleAndRetryCreatesOneVersion() {
        let app = launch()
        openLibrary(in: app)
        app.buttons["Recipes"].firstMatch.tap()
        app.navigationBars.buttons["New recipe"].firstMatch.tap()
        let tile = app.buttons["home.recipe.template.preparation"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 6))
        tile.tap()
        let name = app.textFields["home.recipe.name"].firstMatch
        let save = app.buttons["home.recipe.save"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        let valid = String(repeating: "M", count: 120)
        let invalid = valid + "M"
        let dose = app.textFields["Coffee dose (g)"].firstMatch
        reveal(dose, in: app)
        dose.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        capture("recipe-measurement", in: app)
        let done = app.buttons["Done"].firstMatch
        XCTAssertLessThanOrEqual(dose.frame.maxY, done.frame.minY + 1)
        done.tap()
        reveal(name, in: app)
        name.tap()
        name.typeText(invalid)
        XCTAssertEqual(name.value as? String, invalid)
        save.tap()
        let issue = app.staticTexts["Enter a recipe name of up to 120 characters."].firstMatch
        capture("recipe-invalid", in: app)
        XCTAssertTrue(issue.waitForExistence(timeout: 4))
        XCTAssertTrue(issue.isHittable)
        XCTAssertEqual(name.value as? String, invalid)
        XCTAssertFalse(app.buttons["home.recipe.log"].exists)
        if !app.keyboards.firstMatch.exists { name.tap() }
        name.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(name.value as? String, valid)
        save.doubleTap()
        XCTAssertTrue(app.staticTexts["Your recipe · Version 1"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Your recipe · Version 2"].exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", valid)).count, 1)
        capture("recipe-corrected", in: app)
    }

    func testInvalidMakeKeepsPreparationAndSavesOnceAfterCorrection() {
        let app = launch()
        openLibrary(in: app)
        let create = app.navigationBars.buttons["Log a make"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        create.tap()
        let name = "Morning fog \(UUID().uuidString.prefix(6))"
        let field = app.textFields["home.log.name"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        let done = app.buttons["Done"].firstMatch
        if app.keyboards.firstMatch.exists { done.tap() }

        let expand = app.buttons["Preparation details (optional)"].firstMatch
        reveal(expand, in: app)
        expand.tap()
        let dose = app.textFields["Actual input (g)"].firstMatch
        reveal(dose, in: app)
        dose.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        dose.typeText("0")
        capture("make-measurement", in: app)
        XCTAssertLessThanOrEqual(dose.frame.maxY, done.frame.minY + 1)
        if app.keyboards.firstMatch.exists { done.tap() }
        let reflect = app.buttons["How was it?"].firstMatch
        reveal(reflect, in: app)
        reflect.tap()
        let save = app.buttons["home.log.save"].firstMatch
        reveal(save, in: app)
        save.tap()
        let issue = app.staticTexts["Check your measurements and rating."].firstMatch
        XCTAssertTrue(issue.waitForExistence(timeout: 4))
        XCTAssertTrue(issue.isHittable)
        XCTAssertFalse(app.staticTexts["Saved privately"].exists)
        capture("make-invalid", in: app)
        let edit = app.buttons["Edit preparation"].firstMatch
        reveal(edit, in: app)
        edit.tap()
        XCTAssertTrue(app.navigationBars["What did you make?"].waitForExistence(timeout: 4))
        capture("make-edit-after-error", in: app)
        reveal(dose, in: app)
        XCTAssertEqual(dose.value as? String, "0")
        // A center tap on iPad may put the caret before the zero.
        // Replace the existing selection explicitly.
        dose.tap()
        dose.typeKey("a", modifierFlags: .command)
        dose.typeText("18")
        if app.keyboards.firstMatch.exists { done.tap() }
        XCTAssertEqual(dose.value as? String, "18")
        XCTAssertFalse(issue.exists)
        reveal(reflect, in: app)
        reflect.tap()
        reveal(save, in: app)
        save.doubleTap()
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts[name].exists)
        XCTAssertEqual(app.staticTexts["Coffee"].firstMatch.value as? String, "18 g")
        capture("make-corrected", in: app)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-testing-reset" }
        app.launch()
        openLibrary(in: app)
        XCTAssertFalse(app.buttons[name].firstMatch.exists, "A completed make must not stay in Drafts")
        let entries = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name))
        reveal(entries.firstMatch, in: app)
        XCTAssertEqual(entries.count, 1)
        capture("make-reopened", in: app)
        entries.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["Coffee"].firstMatch.value as? String, "18 g")
    }

    // MARK: - Workbench

    func testWorkbenchBagAndEquipmentCancelWithoutSaving() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-home-workbench-design-qa", "--ui-testing-home-workbench-state=Empty"
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Home Workbench Lab"].waitForExistence(timeout: 8))
        capture("bench-empty", in: app)
        let scan = app.buttons["logASipV3.home.scanBag"].firstMatch
        reveal(scan, in: app)
        scan.tap()
        XCTAssertTrue(app.buttons["logASipV3.home.scan.choosePhoto"].firstMatch.waitForExistence(timeout: 6))
        capture("bench-scan-source", in: app)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let bag = app.buttons["logASipV3.home.addBagManually"].firstMatch
        reveal(bag, in: app)
        bag.tap()
        XCTAssertTrue(app.navigationBars["Add coffee"].waitForExistence(timeout: 5))
        capture("bench-bag", in: app)
        XCTAssertFalse(app.navigationBars.buttons["Save"].firstMatch.isEnabled)
        let roaster = app.textFields["logASipV3.home.bag.roaster"].firstMatch
        roaster.tap()
        roaster.typeText("Quiet mornings")
        XCTAssertTrue(app.navigationBars.buttons["Save"].firstMatch.isEnabled)
        capture("bench-bag-typing", in: app)
        if app.keyboards.firstMatch.exists {
            let done = app.buttons.matching(NSPredicate(format: "label == %@", "Done"))
            XCTAssertEqual(done.count, 1)
            done.firstMatch.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        }
        XCTAssertTrue(app.navigationBars["Add coffee"].exists)
        app.swipeUp()
        let more = app.buttons["More bag details"].firstMatch
        reveal(more, in: app)
        let height = more.frame.height
        capture("bench-bag-more", in: app)
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: 21)).tap()
        let producer = app.textFields["logASipV3.home.bag.producer"].firstMatch
        XCTAssertTrue(producer.waitForExistence(timeout: 4))
        capture("bench-bag-expanded", in: app)
        more.tap()
        XCTAssertTrue(producer.waitForNonExistence(timeout: 4))
        XCTAssertEqual(roaster.value as? String, "Quiet mornings")
        XCTAssertGreaterThanOrEqual(height + 0.001, 44)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let gear = app.buttons["logASipV3.home.addGear"].firstMatch
        reveal(gear, in: app)
        capture("bench-gear-entry", in: app)
        gear.tap()
        XCTAssertTrue(app.navigationBars["Add gear"].waitForExistence(timeout: 5))
        capture("bench-gear", in: app)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(gear.waitForExistence(timeout: 4))
    }

    func testWorkbenchMethodsAndScrolling() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-home-workbench-design-qa", "--ui-testing-home-workbench-state=Pour-over"
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Home Workbench Lab"].waitForExistence(timeout: 8))
        capture("bench-coffee", in: app)
        let edit = app.buttons["Edit Shantawene"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(edit.frame.height + 0.001, 44)
        XCTAssertGreaterThanOrEqual(edit.frame.width + 0.001, 44)
        let method = app.buttons["logASipV3.home.method.espresso"].firstMatch
        XCTAssertGreaterThanOrEqual(method.frame.height + 0.001, 44)
        for index in 1...4 {
            app.swipeUp(velocity: .slow)
            capture("bench-\(index)", in: app)
        }
    }
}
