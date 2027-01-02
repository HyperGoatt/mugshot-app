import XCTest

final class RecipeLibraryUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor private func open(_ key: String, reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reduce-motion", "--ui-testing-home-guest",
                               "--ui-testing-recipe-library=" + key, "--ui-testing-recipe-inbox=" + key]
        if reset { app.launchArguments.append("--ui-testing-reset") }
        app.launch()
        tap("mugshot.tab.saved", app)
        tap("saved.recipes", app)
        return app
    }

    @MainActor private func item(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func tap(_ id: String, _ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = item(id, app)
        XCTAssertTrue(target.exists || target.waitForExistence(timeout: 8), "Missing \(id)", file: file, line: line)
        for _ in 0..<4 where !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.isHittable, "Cannot reach \(id)", file: file, line: line)
        target.tap()
    }

    @MainActor private func card(_ label: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
    }

    @MainActor private func evidence(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func saveSample(_ app: XCUIApplication) {
        tap("recipes.import", app)
        tap("recipe.source.text", app)
        let caption = """
        Pumpkin latte
        2 shots espresso
        20 ml pumpkin syrup
        2 tbsp cold foam
        Stir in syrup.
        Top with foam.
        Pumpkin syrup:
        1 cup water
        1 tsp cinnamon
        Simmer until smooth.
        Cold foam:
        3 tbsp cream
        1 tsp vanilla
        Whisk until fluffy.
        """
        item("recipe.source.text", app).typeText(caption)
        tap("recipe.source.preview", app)
        XCTAssertTrue(item("recipe.confirm", app).waitForExistence(timeout: 6))
        XCTAssertTrue(card("Also save Pumpkin syrup", app).exists)
        XCTAssertTrue(card("Also save Cold foam", app).exists)
        evidence("02-review", app)
        tap("recipe.confirm", app)
        XCTAssertTrue(card("Pumpkin latte", app).waitForExistence(timeout: 6))
    }

    @MainActor func testSaveOnceFindByCinnamonAndReturnToTheSameStep() throws {
        let key = UUID().uuidString
        var app = open(key)
        XCTAssertTrue(item("recipes.import", app).waitForExistence(timeout: 6))
        evidence("01-empty", app)
        saveSample(app)
        evidence("03-first-save", app)
        app.terminate()
        app = open(key, reset: false)
        tap("recipes.ingredients", app)
        let cinnamon = card("Cinnamon", app)
        XCTAssertTrue(cinnamon.waitForExistence(timeout: 6))
        cinnamon.tap()
        let result = card("Via Pumpkin syrup", app)
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        evidence("04-cinnamon", app)
        result.tap()
        XCTAssertTrue(item("recipe.make", app).waitForExistence(timeout: 6))
        evidence("05-detail", app)
        tap("recipe.make", app)
        XCTAssertTrue(item("recipe.instruction", app).waitForExistence(timeout: 8))
        XCTAssertTrue(item("recipe.instruction", app).label.contains("Stir in syrup"))
        XCTAssertTrue(item("recipe.timer", app).exists)
        evidence("06-first-step", app)
        tap("recipe.next", app)
        XCTAssertTrue(item("recipe.instruction", app).label.contains("Top with foam"))
        tap("recipe.seeRecipe", app)
        let foam = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'recipe.reference.' AND label CONTAINS[c] %@", "Cold foam"
        )).firstMatch
        XCTAssertTrue(foam.waitForExistence(timeout: 6))
        foam.tap()
        XCTAssertTrue(app.staticTexts["Whisk until fluffy."].waitForExistence(timeout: 6))
        evidence("07-foam", app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(item("recipe.instruction", app).waitForExistence(timeout: 6))
        XCTAssertTrue(item("recipe.instruction", app).label.contains("Top with foam"))
        tap("recipe.next", app)
        XCTAssertTrue(item("logASipV3.drinkName", app).waitForExistence(timeout: 8))
        XCTAssertEqual(item("logASipV3.drinkName", app).value as? String, "Pumpkin latte")
        evidence("08-capture", app)
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["How was the sip?"].waitForExistence(timeout: 6))
        evidence("09-sip", app)
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 6))
        evidence("10-review", app)
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        evidence("11-saved", app)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForNonExistence(timeout: 6))
    }

    @MainActor private func startDrink(using component: String, named title: String, in app: XCUIApplication) {
        tap("recipes.find", app)
        let search = item("recipes.search", app)
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText(component + "\n")
        let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", component)).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        result.tap()
        tap("recipe.usePart", app)
        let name = item("builder.name", app)
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        name.tap()
        if let initial = name.value as? String, initial != name.placeholderValue {
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: initial.count))
        }
        name.typeText(title)
    }

    @MainActor func testMakeLatteFromComponent() throws {
        let app = open(UUID().uuidString)
        saveSample(app)
        let title = "Pumpkin oat latte"
        startDrink(using: "Pumpkin syrup", named: title, in: app)
        if app.keyboards.firstMatch.exists { app.buttons["Done"].firstMatch.tap() }

        let syrup = app.textFields.matching(NSPredicate(format: "label ==[c] %@", "Amount for Pumpkin syrup"))
        XCTAssertEqual(syrup.count, 1)
        let latte = item("builder.quick.latte", app)
        XCTAssertTrue(latte.waitForExistence(timeout: 6))
        for _ in 0..<3 where !latte.isHittable { app.swipeUp() }
        XCTAssertTrue(latte.isHittable)
        evidence("19-latte-shortcuts", app)
        latte.tap()
        XCTAssertTrue(latte.waitForNonExistence(timeout: 5))
        XCTAssertEqual(syrup.count, 1)
        for (ingredient, amount) in [("Oat milk", "6"), ("Espresso", "2")] {
            let fields = app.textFields.matching(NSPredicate(format: "label ==[c] %@", "Amount for " + ingredient))
            XCTAssertEqual(fields.count, 1, "One editable row for \(ingredient)")
            XCTAssertEqual(fields.firstMatch.value as? String, amount)
            let unit = app.textFields.matching(NSPredicate(format: "label ==[c] %@", "Unit for " + ingredient)).firstMatch
            XCTAssertEqual(unit.value as? String, "oz")
        }
        evidence("20-oat-latte-from-syrup", app)
        tap("builder.save", app)
        let saved = card(title, app)
        XCTAssertTrue(saved.waitForExistence(timeout: 6))
        saved.tap()
        let linkedSyrup = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'recipe.link.' AND label CONTAINS[c] %@", "Pumpkin syrup"
        )).firstMatch
        XCTAssertTrue(linkedSyrup.waitForExistence(timeout: 6))
        XCTAssertTrue(card("6 oz", app).exists)
        XCTAssertTrue(card("2 oz", app).exists)
    }

    @MainActor func testChooseMilkAndTeaFromComponent() {
        let app = open(UUID().uuidString)
        saveSample(app)
        startDrink(using: "Cold foam", named: "Hojicha with cold foam", in: app)
        if app.keyboards.firstMatch.exists { app.buttons["Done"].firstMatch.tap() }

        tap("builder.quick.milk", app)
        let whole = card("Whole milk", app)
        XCTAssertTrue(whole.waitForExistence(timeout: 4))
        evidence("21-choose-milk", app)
        whole.tap()
        XCTAssertTrue(item("builder.quick.milk", app).waitForNonExistence(timeout: 4))
        tap("builder.quick.matcha", app)
        XCTAssertEqual(app.textFields["Amount for Matcha"].value as? String, "3")
        tap("builder.swap.base", app)
        let hojicha = card("Hojicha", app)
        XCTAssertTrue(hojicha.waitForExistence(timeout: 4))
        evidence("22-change-base", app)
        hojicha.tap()
        XCTAssertTrue(app.textFields["Amount for Hojicha"].waitForExistence(timeout: 4))
        tap("builder.swap.milk", app)
        let almond = card("Almond milk", app)
        XCTAssertTrue(almond.waitForExistence(timeout: 4))
        almond.tap()
        XCTAssertTrue(app.textFields["Amount for Almond milk"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.textFields["Amount for Almond milk"].value as? String, "6")
        XCTAssertEqual(app.textFields["Amount for Hojicha"].value as? String, "4")
        XCTAssertEqual(app.textFields["Unit for Hojicha"].value as? String, "g")
        XCTAssertFalse(app.textFields["Amount for Whole milk"].exists)
        XCTAssertFalse(app.textFields["Amount for Matcha"].exists)
        evidence("23-almond-hojicha", app)
    }

    @MainActor func testVisualBuilderPreselectsFoamAndSavesOneDrink() throws {
        let app = open(UUID().uuidString)
        saveSample(app)
        startDrink(using: "Cold foam", named: "Cold brew with Cold foam", in: app)
        evidence("12-build-drink", app)
        tap("builder.save", app)
        XCTAssertTrue(card("Cold brew with Cold foam", app).waitForExistence(timeout: 6))
        evidence("13-photo-grid", app)
        tap("recipes.ingredients", app)
        card("Vanilla", app).tap()
        XCTAssertTrue(card("Pumpkin latte", app).waitForExistence(timeout: 6))
        XCTAssertTrue(card("Cold brew with Cold foam", app).exists)
    }

    @MainActor func testKeepAmountOnlyAfterPrivateSaveAndSeeOriginalFromSameTile() throws {
        let key = UUID().uuidString
        var app = open(key)
        saveSample(app)
        card("Pumpkin latte", app).tap()
        tap("recipe.adjust", app)
        let amount = app.textFields.matching(NSPredicate(format: "label ==[c] %@", "Amount of pumpkin syrup")).firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 6))
        amount.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        amount.typeText("15")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(card("15 ml", app).waitForExistence(timeout: 5))
        evidence("12-this-cup", app)
        tap("recipe.made", app)
        tap("logASipV3.primaryAction", app)
        tap("logASipV3.homeMakeAgain.with_a_tweak", app)
        let change = item("recipe.keepPortions", app)
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        XCTAssertTrue(change.label.contains("15 ml"))
        XCTAssertEqual(change.value as? String, "0")
        XCTAssertLessThan(change.frame.maxY, item("logASipV3.primaryAction", app).frame.minY)
        change.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        evidence("13-keep-amount", app)
        XCTAssertEqual(change.value as? String, "1")
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 6))
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 6))
        app.terminate()

        app = open(key, reset: false)
        // Terminating on the receipt must not offer a completed cup as a draft.
        XCTAssertFalse(item("recipes.resume", app).exists)
        let latte = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'recipes.tile.' AND label CONTAINS[c] %@", "Pumpkin latte"
        )).firstMatch
        XCTAssertTrue(latte.waitForExistence(timeout: 6))
        latte.tap()
        XCTAssertTrue(card("15 ml", app).waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Recipe"].isSelected)
        // Show the version label and serving amounts together on a phone.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.61))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        evidence("14-my-usual", app)
        tap("recipe.version", app)
        XCTAssertTrue(card("20 ml", app).waitForExistence(timeout: 6))
        XCTAssertTrue(item("recipe.version", app).isSelected)
        evidence("15-original", app)
    }

    @MainActor func testAudienceControlsAndMissingPostFieldsNeverBlockPrivateSave() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
                               "--ui-testing-home-guest", "--ui-testing-seed-home-quick-name",
                               "--ui-testing-recipe-library=" + UUID().uuidString]
        app.launch()
        tap("mugshot.tab.add", app)
        tap("logASipV3.context.home", app)
        tap("logASipV3.home.quick", app)
        tap("logASipV3.primaryAction", app)
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Review Mugshot"].waitForExistence(timeout: 6))
        let action = item("logASipV3.primaryAction", app)
        let audience = "logASipV3.visibility.audience."
        let note = "logASipV3.visibility.rawNote."
        XCTAssertTrue(item(audience + "private", app).isSelected)
        XCTAssertTrue(action.isEnabled)
        XCTAssertFalse(item(note + "friends", app).isEnabled)
        tap(audience + "friends", app)
        XCTAssertFalse(action.isEnabled)
        XCTAssertFalse(item(note + "everyone", app).isEnabled)
        XCTAssertTrue(app.buttons["Choose people to tag"].waitForExistence(timeout: 4))
        evidence("16-friends", app)
        app.swipeUp()
        XCTAssertTrue(app.buttons["Choose people to tag"].isHittable)
        evidence("17-tags", app)
        app.swipeDown()
        tap(audience + "everyone", app)
        XCTAssertFalse(action.isEnabled)
        // The translucent publish footer can overlap a partially visible
        // control even when XCTest reports it as hittable.
        if item(note + "everyone", app).frame.maxY >= action.frame.minY {
            app.swipeUp()
        }
        XCTAssertTrue(item(note + "everyone", app).isEnabled)
        tap(note + "everyone", app)
        XCTAssertTrue(item(note + "everyone", app).isSelected)
        tap(audience + "friends", app)
        XCTAssertTrue(item(note + "friends", app).isSelected)
        tap(audience + "private", app)
        XCTAssertTrue(item(note + "private", app).isSelected)
        XCTAssertFalse(app.buttons["Choose people to tag"].exists)
        XCTAssertTrue(action.isEnabled)
        tap("logASipV3.primaryAction", app)
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 6))
    }

    @MainActor func testUsualStartsFreshCaptureAndRecipeCanBeDetached() throws {
        let app = open(UUID().uuidString)
        saveSample(app)
        card("Pumpkin latte", app).tap()
        XCTAssertTrue(app.buttons["Recipe options"].waitForExistence(timeout: 6))
        app.buttons["Recipe options"].tap()
        XCTAssertTrue(app.buttons["Pin to Home"].waitForExistence(timeout: 6))
        app.buttons["Pin to Home"].tap()
        XCTAssertFalse(item("mugshot.tab.add", app).exists && item("mugshot.tab.add", app).isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        tap("mugshot.tab.add", app)
        tap("logASipV3.context.home", app)
        tap("home.again.0", app)
        let name = item("logASipV3.drinkName", app)
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertEqual(name.value as? String, "Pumpkin latte")
        XCTAssertFalse(item("recipe.make", app).exists, "The inactive Saved tab must be hidden.")
        tap("capture.recipe", app)
        tap("recipes.detach", app)
        XCTAssertTrue(item("capture.recipe", app).waitForExistence(timeout: 6))
        XCTAssertEqual(name.value as? String, "Pumpkin latte")
        XCTAssertTrue(item("capture.recipe", app).label.contains("Choose a recipe"))
        evidence("16-fresh-capture", app)
    }

    @MainActor func testNextUpSurvivesRelaunchAndStartsMakingInAdd() throws {
        let key = UUID().uuidString
        var app = open(key)
        saveSample(app)
        tap("recipes.chooseNext", app)
        let plan = card("Pumpkin latte", app)
        XCTAssertTrue(plan.waitForExistence(timeout: 6))
        plan.tap()
        XCTAssertTrue(item("recipes.nextStart", app).waitForExistence(timeout: 7))
        evidence("17-saved-next", app)
        app.terminate()
        app = open(key, reset: false)
        XCTAssertTrue(item("recipes.planned", app).waitForExistence(timeout: 7))
        tap("mugshot.tab.add", app)
        tap("logASipV3.context.home", app)
        XCTAssertTrue(item("logASipV3.home.quick", app).exists)
        tap("recipes.nextStart", app)
        XCTAssertTrue(item("recipe.instruction", app).waitForExistence(timeout: 7))
        XCTAssertTrue(item("recipe.instruction", app).label.contains("Stir in syrup"))
        XCTAssertFalse(app.buttons["Stop timer"].exists)
        tap("recipe.timer", app)
        XCTAssertTrue(item("recipe.stopTimer", app).waitForExistence(timeout: 5))
        tap("recipe.stopTimer", app)
        XCTAssertTrue(item("recipe.timer", app).waitForExistence(timeout: 6))
    }

    @MainActor func testPrivateCollectionKeepsChosenRecipeAcrossLaunch() throws {
        let key = UUID().uuidString
        var app = open(key)
        saveSample(app)
        tap("recipes.collections", app)
        tap("recipes.collection.name", app)
        item("recipes.collection.name", app).typeText("Slow weekends\n")
        tap("recipes.collection.edit", app)
        let choice = card("Pumpkin latte", app)
        XCTAssertTrue(choice.waitForExistence(timeout: 6))
        choice.tap()
        tap("recipes.collection.done", app)
        XCTAssertTrue(card("Pumpkin latte", app).waitForExistence(timeout: 6))
        app.terminate()
        app = open(key, reset: false)
        tap("recipes.collections", app)
        let folder = card("Slow weekends", app)
        XCTAssertTrue(folder.waitForExistence(timeout: 6))
        XCTAssertTrue(folder.label.contains("1 saved"))
        folder.tap()
        XCTAssertTrue(card("Pumpkin latte", app).waitForExistence(timeout: 6))
        evidence("18-private-collection", app)
    }

    @MainActor func testKeepUnfinishedCaptionResumeAndRemoveSingleReview() throws {
        let key = UUID().uuidString
        var app = open(key)
        tap("recipes.import", app)
        tap("recipe.source.text", app)
        let caption = "Iced latte\n20 ml vanilla syrup"
        item("recipe.source.text", app).typeText(caption)
        tap("recipe.keep", app)
        XCTAssertTrue(item("recipes.pending", app).waitForExistence(timeout: 6))
        app.terminate()

        app = open(key, reset: false)
        tap("recipes.pending", app)
        let typed = item("recipe.source.text", app)
        XCTAssertTrue(typed.waitForExistence(timeout: 6))
        XCTAssertEqual(typed.value as? String, caption)
        tap("recipe.source.preview", app)
        XCTAssertTrue(item("recipe.confirm", app).waitForExistence(timeout: 5))
        tap("recipe.remove", app)
        let cancel = app.buttons.matching(NSPredicate(format: "label == %@", "Cancel")).allElementsBoundByIndex
        try XCTUnwrap(cancel.last).tap()
        XCTAssertTrue(item("recipe.confirm", app).exists)
        tap("recipe.remove", app)
        let remove = app.buttons.matching(NSPredicate(format: "label == %@", "Remove from review")).allElementsBoundByIndex
        try XCTUnwrap(remove.last).tap()
        XCTAssertTrue(item("recipes.import", app).waitForExistence(timeout: 6))
        XCTAssertFalse(item("recipes.pending", app).exists)
        XCTAssertFalse(card("Iced latte", app).exists)
    }
}
