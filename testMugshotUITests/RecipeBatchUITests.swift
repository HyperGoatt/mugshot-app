import XCTest

final class RecipeBatchUITests: XCTestCase {
    @MainActor func testPrivateBatchResumesAndOffersOnlyAChosenServing() {
        continueAfterFailure = false
        let key = UUID().uuidString
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reduce-motion", "--ui-testing-home-guest",
                               "--ui-testing-recipe-library=" + key, "--ui-testing-recipe-inbox=" + key]

        func item(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let target = item(id)
            XCTAssertTrue(target.exists || target.waitForExistence(timeout: 8), "Missing \(id)", file: file, line: line)
            for _ in 0..<4 where !target.isHittable { app.swipeUp() }
            XCTAssertTrue(target.isHittable, "Unreachable \(id)", file: file, line: line)
            target.tap()
        }
        func openLibrary() {
            app.launch()
            tap("mugshot.tab.saved")
            tap("saved.recipes")
        }
        func openFoam() {
            tap("recipes.all")
            let foam = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Cold foam")).firstMatch
            XCTAssertTrue(foam.waitForExistence(timeout: 7))
            for _ in 0..<3 where !foam.isHittable { app.swipeUp() }
            foam.tap()
        }
        func evidence(_ title: String) {
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = title
            capture.lifetime = .keepAlways
            add(capture)
        }

        app.launchArguments.append("--ui-testing-reset")
        openLibrary()
        tap("recipes.import")
        tap("recipe.source.text")
        item("recipe.source.text").typeText("""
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
        """)
        tap("recipe.source.preview")
        tap("recipe.confirm")
        openFoam()
        tap("recipe.make")
        XCTAssertTrue(item("recipe.instruction").waitForExistence(timeout: 6))
        evidence("01-batch-making")
        tap("recipe.next")
        XCTAssertTrue(item("recipe.batch.yield").waitForExistence(timeout: 6))
        XCTAssertFalse(item("logASipV3.drinkName").exists)
        tap("recipe.batch.yield")
        item("recipe.batch.yield").typeText("90 ml")
        tap("recipe.batch.pause")
        XCTAssertTrue(item("recipe.batch.resume").waitForExistence(timeout: 6))
        app.terminate()

        app.launchArguments.removeLast()
        openLibrary()
        openFoam()
        tap("recipe.batch.resume")
        let amount = item("recipe.batch.yield")
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "90 ml")
        evidence("02-batch-resumed")
        tap("recipe.batch.save")
        XCTAssertTrue(item("recipe.batch.saved").waitForExistence(timeout: 6))
        XCTAssertFalse(item("logASipV3.drinkName").exists)
        evidence("03-batch-private")
        let latte = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recipe.batch.use.'")).firstMatch
        XCTAssertTrue(latte.waitForExistence(timeout: 5))
        latte.tap()
        XCTAssertTrue(item("recipe.made").waitForExistence(timeout: 6))
        let linked = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recipe.link.' AND label CONTAINS[c] 'Cold foam'")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 5))
        for _ in 0..<3 where !linked.isHittable { app.swipeUp() }
        linked.tap()
        let chosen = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recipe.batch.pick.'")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 5))
        XCTAssertTrue(chosen.isSelected)
        evidence("04-batch-selection")
        chosen.tap()
        XCTAssertFalse(chosen.isSelected)
    }
}
