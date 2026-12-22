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

    @Test func aFlattenedCaptionPreservesAnExplicitRecipeAndHomemadeBatchForReview() throws {
        let text = "Iced Orchard Latte 🍁 I use a milk frotherIced Orchard Latte:* brew a double shot of espresso & add 1/2 tsp butter so it can melt" +
            "* meanwhile, add to 4 oz / 120ml milk of choice (use 5 oz / 150ml for a milder drink):" +
            "* 1/4 tsp orchard spice mix* 0.5 oz / 15ml maple syrup (1 oz / 30ml if you like it sweeter)" +
            "* a pinch of salt* give the espresso a stir & add it to the milk* froth everything together" +
            "* pour it over iceHomemade orchard spice mix:* 2 tsp cinnamon* 1 tsp ginger" +
            "* 1/4 tsp cloves* mix & store in a jar (enough for ~15 lattes)Enjoy!"
        let result = SocialReader.read(source: source, caption: text)
        #expect(result.recipes.count == 1 && result.cafes.isEmpty)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name == "Iced Orchard Latte")
        let batch = try #require(recipe.components.first)
        #expect(batch.items.map(\.amount) == [2, 1, 0.25])
        #expect(batch.yield.contains("15"))
        #expect(recipe.drink.items.first { $0.componentID == batch.id }?.amount == 0.25)
        #expect(recipe.drink.items.first { $0.name.contains("milk") }?.amount == 120)
        #expect(recipe.drink.items.first { $0.name == "espresso" }?.amount == 2)
        #expect(recipe.drink.items.contains { $0.name == "Ice" })
        #expect(recipe.drink.tools == ["Milk frother"])
        #expect(recipe.drink.alternatives?.count == 2)
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func aRepeatedTitleCanStraddleALineSeparatorAndEndWithHashtags() throws {
        let text = "Honey Iced Latte 🍂 Recipe\u{2028}You need a milk frotherHoney Iced Latte:* brew a double shot of espresso" +
            "* 120 ml milk* 1 tsp leaf spice mix* pour over iceHomemade leaf spice mix:* 1 tsp cocoa" +
            "* 2 tsp sugar* mix and store (enough for ~10 lattes)Enjoy!\n\n#icedcoffee #home"
        let draft = try #require(SocialReader.read(source: source, caption: text).recipes.first)
        #expect(draft.drink.name == "Honey Iced Latte")
        #expect(draft.drink.tools == ["Milk frother"])
        #expect(draft.components.first?.yield == "~10 lattes")
        #expect(draft.components.first?.steps == ["mix and store"])
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func onlyAnExplicitTapConfirmsASingleReconstructedCaption() throws {
        let text = "Honey Tea:* 120 ml tea* 1 tsp honey* stir together"
        let reading = SocialReader.read(source: source, caption: text)
        var shared = SocialTicket(owner: "guest", source: source, findings: reading)
        let recipe = try #require(reading.recipes.first)
        #expect(shared.captionForConfirmation?.id == recipe.id)
        #expect(shared.selectedIDs.isEmpty)
        var delayed = shared
        delayed.confirm(.whenReady)
        #expect(delayed.readyIDs(automatic: true).isEmpty)
        var partial = shared
        partial.findings.incomplete = true
        #expect(partial.captionForConfirmation == nil)
        var conflict = shared
        conflict.findings.recipes[0].warn("Conflicting amounts")
        #expect(conflict.captionForConfirmation == nil)
        var incomplete = shared
        incomplete.findings.recipes[0].drink.steps = []
        #expect(incomplete.captionForConfirmation == nil)
        var multiple = shared
        multiple.findings.cafes = [SocialCafe(name: "Leaf")]
        #expect(multiple.captionForConfirmation == nil)
        shared.reviewed.insert(recipe.id)
        shared.confirm(.selection)
        #expect(shared.readyIDs(automatic: true) == [recipe.id])
    }

    @Test func anInstructionInAMeasuredListDoesNotTurnLaterIngredientsIntoSteps() throws {
        let text = """
        Recipe for Vanilla Bean Syrup:
        - 1 cup raw sugar
        - 1 cup water
        Simmer for 12 minutes and let cool
        - 1 tsp vanilla extract
        - 1 tsp salt (optional)
        #coffeetime
        """
        let result = SocialReader.read(source: source, caption: text)
        #expect(result.recipes.count == 1)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Vanilla Bean Syrup")
        #expect(draft.drink.items.map(\.amount) == [1, 1, 1, 1])
        #expect(draft.drink.items.last?.name == "salt (optional)")
        #expect(draft.drink.steps == ["Simmer for 12 minutes and let cool"])
        #expect(draft.asComponent && draft.canSave && !draft.isCompleteForSocialSave)
    }

    @Test func onlyBusinessLikeTagsInsideAListCanSuggestNamesForReview() {
        let text = "Six years living in Austin and these are my coffee shops! ✨Open House - Try their latte." +
            " 🍂\n@oatandhoneycafe\n\n - Breakfast all day. 🥞\n@Green Coffee\n - Such a Cedar Park staple!" +
            " ☕️Moon Room - My favorite. 🍰@coffeeperson - Unrelated account."
        let results = SocialReader.read(source: source, caption: text)
        #expect(results.cafes.map(\.name) == ["Open House", "Oat & Honey", "Green Coffee", "Moon Room"])
        #expect(results.cafes.first { $0.name == "Green Coffee" }?.area == "Cedar Park")
        #expect(results.incomplete && results.cafes.allSatisfy { $0.chosen == nil && !$0.query.contains("@") })
        #expect(SocialReader.read(source: source, caption: "Follow @oatandhoneycafe for updates").isEmpty)
    }

    @Test func anInlineRoundupRequiresAHeadingAndSeparateVenueNames() {
        let caption = "Coffee shops in Austin! ✨Mango House - Try the iced tea. 🍰Bridge Coffee - Order a latte. 🥐Garden Roasters - My favorite place to work. #coffee"
        let result = SocialReader.read(source: source, caption: caption)
        #expect(result.cafes.map(\.name) == ["Mango House", "Bridge Coffee", "Garden Roasters"])
        #expect(result.cafes.allSatisfy { $0.city == "Austin" && $0.chosen == nil })
        #expect(result.cafes.first?.tip == "Try the iced tea.")
        #expect(result.cafes.last?.tip == "My favorite place to work.")
        #expect(result.recipes.isEmpty && result.incomplete)
        for unrelated in [
            "Weekend in Chicago 🤍 Recipe* 1 banana* 3 dates* 50 ml water* Combine well.",
            "Coffee shops in Austin! ✨@someone - Try the tea 🥐@publisher - Discount link",
            "Best weekends ✨Ferns - Listen to music 🍂Rides - Enjoy the weather",
            "Event in Austin 📍First - food and drink 📍Second - parties",
            "Coffee shops in Austin! 🍵Noon - Tea 🍵Noon - Tea",
            "Orchard Tea:* 2 ml syrup* 1 ml milk* stir* A second latte:* 1 oz milk* add ice"
        ] {
            #expect(SocialReader.read(source: source, caption: unrelated).isEmpty)
        }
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
