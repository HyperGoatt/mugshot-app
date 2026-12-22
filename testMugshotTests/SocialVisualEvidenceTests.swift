#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialVisualEvidenceTests {
    // Synthetic scrolling caption. The default and the alternative are both
    // measurements. A second appearance of the spice mix is a batch.
    static let top = """
    10:42
    Find related content
    Creator • 12-6
    Iced Orchard Latte:
    * brew a double shot of espresso & add.
    1/2 tsp butter so it can melt
    * meanwhile, add to 4 oz / 120ml milk of
    choice (use 5 oz / 150ml for a milder
    drink):
    * 1/4 tsp orchard spice mix
    * 0.5 oz / 15ml maple syrup (1 oz / 30ml if
    you like it sweeter)
    * a pinch of salt
    * give the espresso a stir & add it to the
    milk
    * froth everything together
    * pour it over ice
    Homemade orchard spice mix:
    * 2 tsp cinnamon
    * 1 tsp ginger
    16K
    Add comment...
    """
    static let bottom = """
    9:01
    Find related content
    * froth everything together
    * pour it over ice
    Homemade orchard spice mix:
    * 2 tsp cinnamon
    * 1 tsp ginger
    * 1/4 tsp cloves
    * mix & store in a jar (enough for
    ~15 lattes)
    Enjoy!
    #coffeetime
    """
    let source = "https://www.tiktok.com/@example/video/12121"

    @Test func aScrolledRecipeKeepsServingBatchAndAlternativesSeparate() throws {
        let value = SocialReader.read(source: source, caption: "", supplemental: [
            .init(kind: .frame, position: 1, text: Self.top),
            .init(kind: .frame, position: 2, text: Self.bottom)
        ])
        #expect(value.recipes.count == 1)
        let drink = try #require(value.recipes.first)
        #expect(drink.drink.name == "Iced Orchard Latte")
        let part = try #require(drink.selected.first)
        #expect(part.items.map(\.amount) == [2, 1, 0.25])
        #expect(part.yield.contains("15"))
        #expect(drink.drink.items.first { $0.componentID == part.id }?.amount == 0.25)
        #expect(drink.drink.items.first { $0.name.contains("milk") }?.amount == 120)
        #expect(drink.drink.items.first { $0.name.contains("maple") }?.amount == 15)
        #expect(drink.drink.items.first { $0.name.contains("butter") }?.amount == 0.5)
        #expect(drink.drink.items.contains { $0.name == "butter" })
        #expect(drink.drink.steps.contains { $0.contains("froth") })
        #expect(drink.drink.alternatives?.count == 2)
        #expect(!drink.isCompleteForSocialSave)
        #expect(drink.creator == "@example")
        #expect(!drink.drink.items.contains { $0.name.contains("comment") || $0.name.contains("Creator") })
    }

    @Test func cafeOverlayNeedsAnAdjacentDrinkAndRequiresLocationReview() throws {
        let result = SocialReader.read(source: source, caption: "", supplemental: [
            .init(kind: .frame, position: 3, text: "earl grey matcha latte\n@ LEAF\nFollow"),
            .init(kind: .frame, position: 4, text: "earl grey matcha latte\n@ LEAF"),
            .init(kind: .frame, position: 6, text: "iced mocha\n@ Grove House")
        ])
        #expect(result.cafes.map(\.name) == ["LEAF", "Grove House"])
        #expect(result.cafes.map(\.tip) == ["earl grey matcha latte", "iced mocha"])
        #expect(result.cafes.allSatisfy { $0.chosen == nil && $0.city.isEmpty })
        #expect(result.recipes.isEmpty && result.incomplete)
    }

    @Test func aRecommendationWithScreenCountsIsNotARecipe() {
        let result = SocialReader.read(source: source, caption: "", supplemental: [
            .init(kind: .frame, position: 1, text: "Cinnamon latte\n@ Leaf\n55 likes\n2 comments\nTry the latte")
        ])
        #expect(result.cafes.count == 1)
        #expect(result.recipes.isEmpty)
    }

    @Test func handlesAndUnrelatedFramesNeverBecomePlaces() {
        let samples = ["Iced latte\n@coffeecreator", "Follow for more!\n@ Leaf", "Coffee\nSee you next time\n@ Creator", "Latte\n@ https://example.org"]
        for sample in samples {
            let result = SocialReader.read(source: source, caption: "", supplemental: [.init(kind: .frame, position: 3, text: sample)])
            #expect(result.isEmpty)
        }
        #expect(SocialReader.read(source: source, caption: "", supplemental: [
            .init(kind: .frame, position: 2, text: "iced vanilla latte"),
            .init(kind: .frame, position: 4, text: "@ Spring")
        ]).isEmpty)
    }
}
#endif
