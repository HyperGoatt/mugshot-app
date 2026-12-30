import XCTest

/// Uses synthetic local account data; never publishes or synchronizes to production.
final class HomeRecipesJourneyUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testEveryTemplateSavesIndependentlyAndLogsWithoutRequiredFeedback() throws {
        // New coffee recipes use Preparation. The legacy Coffee template
        // remains readable on existing versions and is absent from creation.
        let examples: [(String, String, String?)] = [
            ("Espresso", "preparation", "Espresso"),
            ("Pour over", "preparation", "Pour-over"),
            ("Cold brew", "preparation", "Cold brew"),
            ("Syrup", "component", nil),
            ("Latte", "drink", nil),
            ("Custom", "custom", nil)
        ]
        let run = String(UUID().uuidString.prefix(8))
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-MugshotRoadmap.homeRecipes.v1", "YES", "-MugshotRoadmap.recipeLibrary.v1", "NO"]
        app.launch()
        for (name, template, method) in examples {
            app.buttons["mugshot.tab.journal"].tap()
            let home = app.buttons["Home"].firstMatch
            if !app.buttons["My makes"].firstMatch.exists {
                reveal(home, in: app)
                home.tap()
                let workspace = app.buttons["Open Home"].firstMatch
                reveal(workspace, in: app)
                workspace.tap()
            }
            let recipes = app.buttons["Recipes"].firstMatch
            XCTAssertTrue(recipes.waitForExistence(timeout: 5))
            recipes.tap()
            app.navigationBars.buttons["New recipe"].tap()
            let templateButton = app.buttons["home.recipe.template.\(template)"]
            XCTAssertTrue(templateButton.waitForExistence(timeout: 5))
            templateButton.tap()
            let nameField = app.textFields["home.recipe.name"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 5))
            nameField.tap()
            nameField.typeText("QA \(run) \(name)")
            if let method { chooseMethod(method, in: app) }
            app.buttons["home.recipe.save"].tap()
            let log = app.buttons["home.recipe.log"].firstMatch
            XCTAssertTrue(log.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Your recipe · Version 1"].exists)
            reveal(log, in: app)
            if name == "Espresso" { capture("espresso-recipe-ready", in: app) }
            log.tap()
            let creation = app.textFields["home.log.name"].firstMatch
            let hasName = creation.waitForExistence(timeout: 6)
            if !hasName || name == "Espresso" { capture("espresso-log-open", in: app) }
            XCTAssertTrue(hasName)
            XCTAssertEqual(creation.value as? String, "QA \(run) \(name)")
            let reflect = app.buttons["How was it?"]
            reveal(reflect, in: app)
            reflect.tap()
            let save = app.buttons["home.log.save"]
            reveal(save, in: app)
            save.tap()
            XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Unrated"].exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Saved \(name) without photo or rating"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
            app.launch()
        }
    }

    @MainActor
    func testGuidedPourOverAndColdBrewBatchResume() throws {
        let run = String(UUID().uuidString.prefix(8))
        let app = launchApp()
        openRecipes(in: app)

        app.navigationBars.buttons["New recipe"].tap()
        app.buttons["home.recipe.template.preparation"].tap()
        enter("QA \(run) Guided pour-over", in: app.textFields["home.recipe.name"])
        chooseMethod("Pour-over", in: app)
        reveal(app.buttons["home.recipe.save"], in: app)
        app.buttons["home.recipe.save"].tap()

        XCTAssertTrue(app.buttons["home.recipe.make"].waitForExistence(timeout: 5))
        reveal(app.buttons["home.recipe.make"], in: app)
        app.buttons["home.recipe.make"].tap()
        reveal(app.staticTexts["Bloom"], in: app)
        XCTAssertTrue(app.staticTexts["Bloom"].exists)
        assertCumulativeWater("60 grams", in: app)
        capture("guided-bloom", in: app)
        reveal(app.buttons["home.make.next"], in: app)
        app.buttons["home.make.next"].tap()
        assertCumulativeWater("180 grams", in: app)
        reveal(app.buttons["home.make.next"], in: app)
        app.buttons["home.make.next"].tap()
        assertCumulativeWater("300 grams", in: app)
        reveal(app.buttons["home.make.finish"], in: app)
        app.buttons["home.make.finish"].tap()
        completeUnratedLog(in: app)

        app.terminate()
        app.launch()
        openRecipes(in: app)
        app.navigationBars.buttons["New recipe"].tap()
        app.buttons["home.recipe.template.preparation"].tap()
        let batchName = "QA \(run) Overnight cold brew"
        enter(batchName, in: app.textFields["home.recipe.name"])
        chooseMethod("Cold brew", in: app)
        reveal(app.buttons["home.recipe.save"], in: app)
        app.buttons["home.recipe.save"].tap()
        let make = app.buttons["home.recipe.make"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        reveal(make, in: app)
        capture("guided-cold-recipe", in: app)
        make.tap()
        let ready = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Ready around")).firstMatch
        let shown = ready.waitForExistence(timeout: 5)
        capture("guided-cold-ready", in: app)
        XCTAssertTrue(shown)

        app.terminate()
        app.launch()
        openHome(in: app)
        capture("guided-resume", in: app)
        let resumable = app.buttons[batchName]
        XCTAssertTrue(resumable.waitForExistence(timeout: 5))
        resumable.tap()
        reveal(app.buttons["home.make.finish"], in: app)
        app.buttons["home.make.finish"].tap()
        completeUnratedLog(in: app)
        capture("batch-saved", in: app)
        let serving = app.buttons["Log a serving from this batch"]
        reveal(serving, in: app)
        XCTAssertTrue(serving.isHittable)
        serving.tap()
        let amount = app.textFields["Serving amount (ml)"].firstMatch
        reveal(amount, in: app)
        XCTAssertTrue(amount.isHittable)
        capture("batch-serving", in: app)
    }

    @MainActor
    func testCompleteDrinkLinksAndPreparesAReusableComponent() throws {
        let run = String(UUID().uuidString.prefix(8))
        let componentName = "QA \(run) Brown sugar syrup"
        let drinkName = "QA \(run) Cloud latte"
        let app = launchApp()
        openRecipes(in: app)

        app.navigationBars.buttons["New recipe"].tap()
        app.buttons["home.recipe.template.component"].tap()
        enter(componentName, in: app.textFields["home.recipe.name"])
        let done = app.buttons["Done"].firstMatch
        if app.keyboards.firstMatch.exists && done.isHittable { done.tap() }
        let add = app.buttons["Add ingredient"].firstMatch
        reveal(add, in: app)
        capture("ingredient-action", in: app)
        add.tap()
        capture("new-ingredient", in: app)
        XCTAssertTrue(app.buttons["home.recipe.save"].exists)
        XCTAssertFalse(app.buttons["home.recipe.log"].exists)
        reveal(app.textFields["Ingredient"].firstMatch, in: app)
        enter("Brown sugar", in: app.textFields["Ingredient"].firstMatch)
        reveal(app.buttons["home.recipe.save"], in: app)
        app.buttons["home.recipe.save"].tap()
        XCTAssertTrue(app.buttons["home.recipe.make"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        openRecipes(in: app)
        app.navigationBars.buttons["New recipe"].tap()
        app.buttons["home.recipe.template.drink"].tap()
        enter(drinkName, in: app.textFields["home.recipe.name"])
        let link = app.buttons["home.recipe.link"]
        if app.keyboards.firstMatch.exists && done.isHittable { done.tap() }
        reveal(link, in: app)
        link.tap()
        capture("linked-picker", in: app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        enter(componentName, in: search)
        XCTAssertTrue(app.staticTexts[componentName].waitForExistence(timeout: 5))
        capture("recipe-link", in: app)
        let version = app.buttons["Link version 1"].firstMatch
        if app.keyboards.firstMatch.exists {
            app.keyboards.buttons["Search"].firstMatch.tap()
        }
        reveal(version, in: app)
        version.tap()
        reveal(app.buttons["home.recipe.save"], in: app)
        app.buttons["home.recipe.save"].tap()
        app.buttons["home.recipe.make"].tap()
        let prepare = app.buttons["Prepare \(componentName)"]
        reveal(prepare, in: app)
        prepare.tap()
        XCTAssertTrue(app.staticTexts["This prepares a component for your drink. It does not create a separate journal entry."].waitForExistence(timeout: 5))
        capture("guided-component", in: app)
        let ready = app.buttons["Ready for my drink"]
        reveal(ready, in: app)
        ready.tap()
        reveal(app.buttons["home.make.finish"], in: app)
        app.buttons["home.make.finish"].tap()
        completeUnratedLog(in: app)
        XCTAssertTrue(app.staticTexts["Saved privately"].exists)
    }

    @MainActor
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

    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-MugshotRoadmap.homeRecipes.v1", "YES", "-MugshotRoadmap.recipeLibrary.v1", "NO"]
        app.launch()
        return app
    }

    @MainActor
    private func openHome(in app: XCUIApplication) {
        app.buttons["mugshot.tab.journal"].tap()
        if !app.buttons["My makes"].firstMatch.exists {
            let home = app.buttons["Home"].firstMatch
            reveal(home, in: app)
            home.tap()
            let workspace = app.buttons["Open Home"].firstMatch
            reveal(workspace, in: app)
            workspace.tap()
        }
        // SwiftUI exposes this segmented picker as its child buttons on some
        // simulator/runtime combinations, so assert the stable destination
        // control instead of relying on the container's accessibility role.
        XCTAssertTrue(app.buttons["Recipes"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    private func openRecipes(in app: XCUIApplication) {
        openHome(in: app)
        let recipes = app.buttons["Recipes"].firstMatch
        XCTAssertTrue(recipes.waitForExistence(timeout: 5))
        recipes.tap()
    }

    @MainActor
    private func chooseMethod(_ method: String, in app: XCUIApplication) {
        let done = app.buttons["Done"].firstMatch
        if app.keyboards.firstMatch.exists && done.isHittable { done.tap() }
        let picker = app.buttons["home.recipe.method"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        reveal(picker, in: app)
        picker.tap()
        let choice = app.buttons[method].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    @MainActor
    private func enter(_ value: String, in field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(value)
    }

    @MainActor
    private func completeUnratedLog(in app: XCUIApplication) {
        let reflect = app.buttons["How was it?"]
        reveal(reflect, in: app)
        reflect.tap()
        let save = app.buttons["home.log.save"]
        reveal(save, in: app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Unrated"].exists)
    }

    @MainActor
    private func assertCumulativeWater(_ expected: String, in app: XCUIApplication) {
        let target = app.descendants(matching: .any)["home.make.cumulative-water"]
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        XCTAssertEqual(target.value as? String, expected)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if element.exists && element.isHittable {
                // Avoid an action whose center is obscured by an inset.
                let nav = app.navigationBars.firstMatch
                let bar = app.buttons["mugshot.tab.journal"].firstMatch
                if (!bar.exists || !bar.isHittable || element.frame.midY < bar.frame.minY)
                    && (!nav.exists || element.frame.midY > nav.frame.maxY || element.identifier == "home.recipe.save") { return }
            }
            let keyboard = app.keyboards.firstMatch
            let done = app.buttons["Done"].firstMatch
            if keyboard.exists && done.exists && done.isHittable {
                done.tap()
            } else if keyboard.exists {
                let start = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: app.frame.width * 0.5, dy: keyboard.frame.minY - 36))
                start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -130)))
            } else if element.exists && element.frame.midY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTFail("Could not reveal \(element) between the toolbar and the footer.")
    }
}
