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

    @Test func longSingleLineCaptionsKeepBulletsOutOfTheNumberedMethod() throws {
        let text = "A cozy hazelnut latte for chilly days! Save this drink for the weekend. For one cup: " +
            "- 2 tsp cocoa powder, approximately 9 g - 1 tsp agave, about 5 g - A splash of hot water " +
            "- 3 drops hazelnut extract. Three, and only three. Trust me! - ½ tsp vanilla paste, approx. 2.5 g " +
            "- A pinch of salt - A double shot of espresso - 170 ml oat milk, about 6 fl oz - Cocoa nibs, optional " +
            "1. Stir the cocoa with water and agave until smooth. 2. Add the extract, vanilla and salt. " +
            "3. Brew over the mixture. 4. Steam the milk. 5. Hold the foam back and pour. " +
            "6. Finish with cocoa nibs. Follow for more drinks! " + String(repeating: "#homemade ", count: 42)
        #expect(text.utf8.count > 900)
        let media: [SocialEvidence] = [
            .init(kind: .frame, position: 1, text: "HAZELNUT LATTE\nFull recipe in the caption\nFollow for more drinks\nBRAND BY A"),
            .init(kind: .frame, position: 3, text: "2 tsp (9g) Cocoa Powder"),
            .init(kind: .speech, position: 4, text: "I make this one every winter. Add two teaspoons of cocoa powder. Stir well.")
        ]
        for extras in [[], media] {
            let findings = SocialReader.read(source: source, caption: text, supplemental: extras)
            let draft = try #require(findings.recipes.first)
            #expect(findings.recipes.count == 1 && !findings.incomplete)
            #expect(draft.drink.name == "Hazelnut Latte")
            #expect(draft.drink.items.map(\.name) == ["cocoa powder", "agave", "hot water", "hazelnut extract",
                "vanilla paste", "salt", "espresso", "oat milk", "Cocoa nibs (optional)"])
            #expect(draft.drink.items.map(\.quantity) == ["2 tsp", "1 tsp", "splash", "3 drops", "0.5 tsp",
                                                        "pinch", "2 shots", "170 ml", ""])
            #expect(draft.drink.steps.count == 6)
            #expect(draft.drink.steps.last == "Finish with cocoa nibs.")
            #expect(draft.components.isEmpty)
            let ticket = SocialTicket(owner: "guest", source: source, findings: findings)
            #expect(ticket.captionForConfirmation?.id == draft.id && ticket.selectedIDs.isEmpty)
        }
    }

    @Test func aNumberedListNeedsOneTitleOneServingAndConsistentSteps() throws {
        let intro = "Maple Tea • 1/2 tsp vanilla • 120 ml tea • 1 tbsp maple syrup "
        let steps = "1) Mix the vanilla and syrup. 2) Pour the tea. 3) Serve."
        let result = SocialReader.read(source: source, caption: intro + steps)
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.name == "Maple Tea" && drink.items.count == 3 && drink.steps.count == 3)
        let different = SocialReader.read(source: source, caption: intro + steps, supplemental: [
            .init(kind: .frame, position: 1, text: "2 tbsp maple syrup")
        ])
        #expect(different.captionRecipe == nil)
        #expect(different.recipes.first?.drink.items.last?.amount == 1)
        for bad in [
            intro + "1. Mix. 3. Serve.", intro + "1. Stir. 1. Serve.",
            intro + "1. Follow for updates. 2. Visit our shop.", intro + steps + " Berry Tea: - 1 tsp honey - 1 cup tea 1. Mix.",
            "Herbal Tea - 2 tsp sugar - 3 tsp sugar 1. Mix it. 2. Serve it.",
            "Try this! - 2 tsp cocoa - 100 ml milk 1. Stir. 2. Pour.",
            "1. Cafe on the corner. 2. Cafe near the station."
        ] {
            let match = SocialReader.read(source: source, caption: bad)
            #expect(match.captionRecipe == nil)
        }
    }

    @Test func overlaysAndSmallTalkAloneCannotSupplyIngredients() {
        let content = [
            SocialEvidence(kind: .frame, position: 1, text: "Orange Mocha\nFull recipe in the caption\nFollow for more coffee\nLogo on a cup"),
            SocialEvidence(kind: .speech, position: 4, text: "It is my favorite one this year. Stir gently. Serve right away.")
        ]
        let result = SocialReader.read(source: source, caption: "", supplemental: content)
        #expect(result.recipes.isEmpty)
    }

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


    @Test func subtitlesCannotBecomeAnotherBatchInAMeasuredCaption() throws {
        let text = """
        Recipe for Orchard Syrup:
        - 1 cup water
        - 1 cup raw sugar
        Simmer until clear and let cool
        - 1 tsp vanilla
        - 1 tsp salt (optional)
        """
        let result = SocialReader.read(source: source, caption: text, supplemental: [
            .init(kind: .frame, position: 1, text: "Orchard Lattes\n(homemade syrup)"),
            .init(kind: .frame, position: 6, text: "DEMO\nRecipe in caption\nHOT WATER"),
            .init(kind: .speech, position: 8, text: "I like a little spice in the winter.")
        ])
        let draft = try #require(result.recipes.first)
        #expect(result.recipes.count == 1 && draft.asComponent && draft.components.isEmpty)
        #expect(draft.drink.items.map(\.name) == ["water", "raw sugar", "vanilla", "salt (optional)"])
        #expect(draft.drink.steps == ["Simmer until clear and let cool"])
        #expect(SocialTicket(owner: "guest", source: source, findings: result).captionForConfirmation != nil)
    }

    @Test func spokenFinishingStepNeedsMatchingWrittenIngredientsAndAmounts() throws {
        let caption = """
        Recipe for Orchard Syrup:
        - 1 cup water
        - 1 cup sugar
        Simmer and let cool to the side
        - 1 tsp pear extract
        - 2 tsp orange blossom water
        - 1 tsp salt (optional)
        """
        func read(_ sentence: String) -> SocialFindings {
            SocialReader.read(source: source, caption: caption, supplemental: [
                .init(kind: .speech, position: 8, text: sentence)
            ])
        }
        let phrase = "After simmering, let it cool before you go in with one teaspoon of pear extract and two teaspoons of orange blossom water."
        let result = read(phrase)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.steps == ["Simmer and let cool to the side", "Once cool, add pear extract and orange blossom water."])
        #expect(recipe.drink.items.count == 5 && recipe.drink.items.last?.name == "salt (optional)")
        #expect(!recipe.isCompleteForSocialSave)
        let mismatch = read("Let it cool before you add two teaspoons of pear extract.")
        #expect(mismatch.recipes.first?.drink.steps.count == 1 && mismatch.captionRecipe == nil)
        for invalid in ["Never let it cool before you add one teaspoon of pear extract.",
                        "Once cool, add one teaspoon of pear extract or maple.",
                        "Let it cool before you add one teaspoon of an unknown ingredient."] {
            #expect(read(invalid).recipes.first?.drink.steps.count == 1)
        }
    }

    @Test func aCaptionAndASeparateSpokenAmountNeedReviewWithoutEditingTheCaption() throws {
        let text = "Honey Tea:* 120 ml tea* 1 tsp honey* stir together"
        let result = SocialReader.read(source: source, caption: text, supplemental: [
            .init(kind: .speech, position: 2, text: "2 tsp honey"),
            .init(kind: .frame, position: 4, text: "Cafe: Harbor Leaf, Portland")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [120, 1])
        #expect(draft.drink.steps == ["stir together"])
        #expect(draft.warnings.contains { $0.contains("honey") })
        #expect(result.cafes.map(\.name) == ["Harbor Leaf"])
        #expect(result.captionRecipe == nil)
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
