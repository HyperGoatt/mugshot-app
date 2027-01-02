import Foundation
import Testing
@testable import testMugshot

struct RecipeDiscoveryTests {
    private func item(_ name: String, day: Int, component: Bool = false,
                      ingredients: [HomeRecipeIngredient] = []) -> HomeRecipeRecord {
        var content = HomeRecipeContent.namedCup(name)
        if component { content.template = .component }
        content.ingredients = ingredients
        return HomeRecipeRecord(versions: [.init(createdAt: Date(timeIntervalSince1970: Double(day)), content: content)])
    }

    @Test func nextUpAndLatestSaveHaveIndependentPositions() {
        let next = item("Matcha", day: 2), new = item("Orange latte", day: 3), old = item("Chai", day: 1)
        let syrup = item("Vanilla syrup", day: 4, component: true)
        var state = HomeRecipeWorkspace(recipes: [old, new, next, syrup])
        state.library.nextUp = next.id
        let saved = RecipeFrontPage(state, fromAdd: false)
        #expect(saved.planned?.id == next.id)
        #expect(saved.latest?.id == syrup.id)
        #expect(saved.recent.map(\.id) == [new.id, old.id])
        let add = RecipeFrontPage(state, fromAdd: true)
        #expect(add.latest == nil)
        #expect(add.recent.map(\.id) == [syrup.id, new.id, old.id])
        state.library.nextUp = syrup.id
        #expect(RecipeFrontPage(state, fromAdd: false).planned == nil)
        state.library.nextUp = next.id
        state.recipes[2].isArchived = true
        #expect(RecipeFrontPage(state, fromAdd: false).planned == nil)
    }

    @Test func queryMatchesTheActualLinkedIngredientAndItsCreator() throws {
        var syrup = item("Pear syrup", day: 1, component: true, ingredients: [.init(name: "Cinnamon")])
        let original = try #require(syrup.reference)
        let linked = HomeRecipeIngredient(name: "Pear syrup", recipe: original)
        var cup = item("Iced chai", day: 2, ingredients: [linked])
        cup.versions[0].content.creatorCredit = "@Ren"
        cup.versions[0].content.sourceURL = "https://www.instagram.com/reel/sample/"
        syrup.versions.append(HomeRecipeVersion(number: 2, content: .namedCup("Ginger syrup")))
        let state = HomeRecipeWorkspace(recipes: [cup, syrup])
        let index = RecipeDiscoveryIndex(state)
        #expect(index.results("ren cinnamon", filter: .imported).map(\.id) == [cup.id])
        #expect(index.results("chai ginger", filter: .all).isEmpty)
        #expect(index.results("instagram", filter: .iced).map(\.id) == [cup.id])
        let match = try #require(index.suggestions(["Cinnamon"]).first)
        #expect(match.recipe.id == cup.id)
        #expect(match.exact == 0)
        #expect(match.missing == ["Pear syrup"])
        #expect(match.via == ["Pear syrup"])
    }

    @Test func inspirationNeverClaimsASubstitutionIsOnHand() throws {
        let cup = item("Strawberry matcha", day: 2, ingredients: [
            .init(name: "Matcha"), .init(name: "Milk"), .init(name: "Strawberry syrup"),
            .init(name: "Ice"), .init(name: "Water")
        ])
        let state = HomeRecipeWorkspace(recipes: [cup])
        let index = RecipeDiscoveryIndex(state)
        let suggestion = try #require(index.suggestions(["matcha", "Oat milk", "Strawberries"]).first)
        #expect(suggestion.exact == 1)
        #expect(suggestion.swaps.count == 2)
        #expect(!index.options.contains("Water"))
        #expect(index.suggestions([]).isEmpty)
        #expect(state.recipes == [cup])
    }

    @Test func onlyLoggedCupsCountForHistory() {
        let a = item("Latte", day: 3), b = item("Matcha", day: 2), c = item("Foam", day: 1, component: true)
        var state = HomeRecipeWorkspace(recipes: [a,b,c])
        state.attempts = [
            .init(name: "Latte", recipe: a.reference, rating: 5),
            .init(name: "Matcha", recipe: b.reference, rating: 4.3, makeAgain: .withATweak, savedAt: Date())
        ]
        state.library.favorites = [a.id]
        let index = RecipeDiscoveryIndex(state)
        #expect(index.results("", filter: .untried).map(\.id) == [a.id])
        #expect(index.results("", filter: .favorites).map(\.id) == [a.id])
        #expect(index.results("", filter: .improve).map(\.id) == [b.id])
        #expect(index.results("", filter: .highest).map(\.id) == [b.id])
        #expect(index.results("", filter: .components).map(\.id) == [c.id])
    }

    @Test func aDelayedSaveDoesNotChangeWhichDrinkWasMadeLast() {
        let latte = item("Latte", day: 1), chai = item("Chai", day: 2)
        var state = HomeRecipeWorkspace(recipes: [latte, chai])
        let first = Date(timeIntervalSince1970: 100)
        state.attempts = [
            .init(createdAt: first, name: "Latte", recipe: latte.reference,
                  makeAgain: .withATweak, savedAt: first.addingTimeInterval(300)),
            .init(createdAt: first.addingTimeInterval(100), name: "Latte", recipe: latte.reference,
                  savedAt: first.addingTimeInterval(110)),
            .init(createdAt: first.addingTimeInterval(200), name: "Chai", recipe: chai.reference,
                  savedAt: first.addingTimeInterval(210))
        ]
        let index = RecipeDiscoveryIndex(state)
        #expect(index.results("", filter: .improve).isEmpty)
        #expect(index.results("", filter: .recent).map(\.id) == [chai.id, latte.id])
    }

    @Test func explicitEditorChoicesOutrankInferenceAndIgnoreHiddenPostEditions() {
        var cup = item("Iced matcha", day: 1)
        cup.versions[0].content.tags = ["Hot", "Coffee"]
        cup.versions[0].content.fields = [
            .init(label: "Prep time (min)", value: "4,5", stableKey: "mugshot.prep.minutes"),
            .init(label: "Equipment", value: "Nespresso", stableKey: "mugshot.equipment")
        ]
        var hidden = item("Latte posted", day: 2, ingredients: [.init(name: "Private syrup")])
        hidden.isPostEdition = true
        let index = RecipeDiscoveryIndex(HomeRecipeWorkspace(recipes: [cup, hidden]))
        #expect(index.results("", filter: .all).map(\.id) == [cup.id])
        #expect(index.results("Nespresso", filter: .coffee).map(\.id) == [cup.id])
        #expect(index.results("", filter: .matcha).isEmpty)
        #expect(index.results("", filter: .iced).isEmpty)
        #expect(index.results("", filter: .hot).count == 1)
        #expect(index.results("", filter: .quick).count == 1)
        #expect(!index.options.contains("Private syrup"))
    }
}
