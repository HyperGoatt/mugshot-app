#if DEBUG
import CoreGraphics
import CoreText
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

    @Test func aMovingCardRetainsItsServingAndCompletePreparationAcrossTheScreenEdge() throws {
        let opening = """
        Lime Mint Tea:
        * 150 ml green tea
        * 20 ml mint syrup
        * stir until cold
        Homemade mint syrup:
        * 80 g sugar
        * 100 ml water
        """
        let closing = """
        Homemade mint syrup:
        * 80 g sugar
        * 100 ml water
        * 5 g mint
        * simmer for five minutes (makes 8 servings)
        """
        let post = SocialPostEvidence(caption: "", media: [
            .init(kind: .frame, position: 3, text: opening + "\n7K\nAdd comment..."),
            .init(kind: .frame, position: 4, text: "9:41\nFind related content\n" + closing)
        ], cues: [])
        let found = SocialReader.read(source: source, caption: "", supplemental: post.blocks)
        let draft = try #require(found.recipes.first)
        let batch = try #require(draft.selected.first)
        #expect(draft.drink.name == "Lime Mint Tea" && batch.name.lowercased() == "mint syrup")
        #expect(draft.drink.items.first { $0.componentID == batch.id }?.quantity == "20 ml")
        #expect(batch.items.map(\.quantity) == ["80 g", "100 ml", "5 g"])
        #expect(batch.steps.count == 1 && batch.yield.contains("8"))
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func onlyAdjacentViewsOfTheSameMeasuredListCanFormOneScrollingCard() {
        let start = SocialEvidence(kind: .frame, position: 1, text: "Berry Tea:\n1 cup tea\n2 tsp honey\n1.5 g spice")
        for (kind, position, words) in [(SocialEvidence.Kind.frame, 2, "1.5 g spice"),
                                        (.frame, 2, "2 tsp honey\n15 g spice"),
                                        (.frame, 20, "2 tsp honey\n1.5 g spice"),
                                        (.speech, 2, "2 tsp honey\n1.5 g spice"),
                                        (.slide, 2, "2 tsp honey\n1.5 g spice")] {
            let end = SocialEvidence(kind: kind, position: position, text: words + "\nStir.\nServe.")
            #expect(SocialVisualEvidence.scrollingCard([start, end]) == nil)
        }
        let repeatOnly = SocialEvidence(kind: .frame, position: 2, text: "2 tsp honey\n1.5 g spice")
        #expect(SocialVisualEvidence.scrollingCard([start, repeatOnly]) == nil)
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

    @Test func compactListsKeepUncertainRowsOutOfQuickConfirmation() throws {
        let rows: [(String, String, String)] = [
            ("espresso", "espresso", ""), ("? tsp maple syrup", "maple syrup", "tsp"),
            ("1 or 2 tsp cocoa powder", "cocoa powder", "1 or 2 tsp"),
            ("½–1 tsp cocoa powder", "cocoa powder", "½–1 tsp"),
            ("⅓ or ½ tsp ginger", "ginger", "⅓ or ½ tsp"),
            ("1 tsp or 2 tsp sugar", "sugar", "1 tsp or 2 tsp")
        ]
        for separator in ["* ", " • ", " ∙ ", " · "] {
            for (row, name, measure) in rows {
                let text = ["Pearl Mocha:", "3 tsp pear syrup", "125 ml coconut milk", row,
                            "Stir gently. Pour over ice."].joined(separator: separator)
                let found = SocialReader.read(source: source, caption: text)
                let draft = try #require(found.recipes.first)
                let ticket = SocialTicket(owner: "guest", source: source, findings: found)
                #expect(found.captionRecipe == nil && !draft.isCompleteForSocialSave)
                #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                #expect(draft.drink.items.prefix(2).map(\.quantity) == ["3 tsp", "125 ml"])
                let item = try #require(draft.drink.items.first { $0.name == name })
                #expect(item.amount == nil && item.unit == measure)
                #expect(draft.drink.hasMethod)
            }
        }
    }

    @Test func kitchenMeasuresAndSpokenNumbersSurviveCompactLists() throws {
        let text = "Snowfall Latte:* two shots espresso* 100 ml milk* a dash of maple syrup* 1 tsp sugar* Stir and serve."
        let found = SocialReader.read(source: source, caption: text)
        let draft = try #require(found.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["espresso", "milk", "maple syrup", "sugar"])
        #expect(draft.drink.items.map(\.quantity) == ["2 shots", "100 ml", "dash", "1 tsp"])
        #expect(!draft.isCompleteForSocialSave && found.captionRecipe == draft.id)
    }

    @Test func anUnclassifiedBulletCannotDisappearIntoACompleteCard() throws {
        for ambiguous in ["1·5 tsp flour", "1∙5 tsp flour", "2*5 tsp flour", "?? measures of something", "2–? scoops powder", "a very small bit of something"] {
            let text = "Winter Tea:* 2 tbsp cherry syrup* 120 ml tea* \(ambiguous)* Shake well."
            let found = SocialReader.read(source: source, caption: text)
            let draft = try #require(found.recipes.first)
            let ticket = SocialTicket(owner: "guest", source: source, findings: found)
            #expect(!draft.isCompleteForSocialSave && found.captionRecipe == nil)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
            #expect(draft.drink.items.prefix(2).map(\.quantity) == ["2 tbsp", "120 ml"])
            #expect(!draft.drink.items.contains { $0.name.contains("flour") && $0.amount != nil })
        }
    }

    @Test func explicitlySeparatedIngredientRowsSurviveTheNarrationFallback() throws {
        for separator in ["\n", "; ", " - "] {
            let rows = ["toasted sesame seeds", "cashew milk", "? tsp lime juice", "mint leaves",
                        "? tsp berry syrup", "some rose water", "a few splashes of cream",
                        "espresso", "salt"]
            for (index, row) in rows.enumerated() {
                var fields = ["Toasted Mocha:", "2 tsp cherry syrup", "130 ml milk", "Shake well."]
                fields.insert(row, at: 1 + index % 3)
                let caption = fields.joined(separator: separator)
                let found = SocialReader.read(source: source, caption: caption)
                let draft = try #require(found.recipes.first)
                let label = row.replacingOccurrences(of: #"^(?:\? tsp |some |a few splashes of )"#,
                                                     with: "", options: .regularExpression)
                let item = try #require(draft.drink.items.first { $0.name == label })
                let unit = row.hasPrefix("?") ? "tsp" : (row.hasPrefix("a few ") ? "a few splashes" : "")
                #expect(item.amount == nil && item.unit == unit)
                #expect(draft.warnings.contains { $0.contains("no amount") })
                #expect(draft.drink.items.compactMap(\.amount) == [2, 130])
                let ticket = SocialTicket(owner: "guest", source: source, findings: found)
                #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func standaloneUnknownsRequireReviewButConversationIsNotAnIngredient() throws {
        for (row, uncertain) in [("aromatics", true), ("? g", true), ("fresh garnish", true), ("Very refreshing!", false),
                                 ("Fresh fruit makes this perfect.", false), ("Follow for more", false), ("I make this every morning.", false)] {
            let caption = "Mellow Chai\n120 ml tea\n\(row)\n2 tsp agave\nStir well."
            let found = SocialReader.read(source: source, caption: caption)
            let draft = try #require(found.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["tea", "agave"])
            let ticket = SocialTicket(owner: "guest", source: source, findings: found)
            if uncertain {
                #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(draft.warnings.count <= 1)
            }
        }
    }

    @Test func servingIntroductionsKeepTheFirstQuantityWithoutBorrowingASecondDrink() throws {
        for opening in ["My version uses", "This recipe calls for", "I used", "We’ll use", "Ours takes"] {
            let claim = opening + " ½ tsp allspice plus 145 ml whole milk."
            let result = SocialReader.read(source: source, caption: "Evening Chai\n\(claim) Mix until combined.")
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["allspice", "whole milk"])
            #expect(recipe.drink.items.map(\.amount) == [0.5, 145])
            #expect(recipe.drink.steps == ["Mix until combined."])
        }
        for other in ["A different drink uses", "Their sampler includes", "A storage jar holds", "I never use"] {
            let claim = other + " ½ tsp allspice plus 145 ml whole milk."
            let result = SocialReader.read(source: source, caption: "Evening Chai\n\(claim) Mix until combined.")
            #expect(result.recipes.isEmpty)
        }
    }

    @Test func qualifiedSpoonCountsKeepTheirModifierAndOriginalMethod() throws {
        let additions: [(String, Double, String)] = [
            ("Whisk in precisely two level tablespoons of tahini.", 2, "level tablespoons"),
            ("Mix in one and a half level teaspoons of tahini.", 1.5, "level teaspoons"),
            ("Add half a level teaspoon of tahini.", 0.5, "level teaspoon"),
            ("Spoon in one spoonful of tahini.", 1, "spoonful"),
            ("Add exactly 1¾ teaspoons of tahini.", 1.75, "teaspoons")
        ]
        for (index, addition) in additions.enumerated() {
            let words = ["Blend 134 ml milk.", "Add 2 shots espresso.", addition.0]
            let clues = words.enumerated().map {
                SocialEvidence(kind: .speech, position: 4 * $0.offset, text: $0.element,
                               channel: index.isMultiple(of: 2) ? .timed : .spoken)
            }
            let found = SocialReader.read(source: source, caption: "Seed Latte", supplemental: clues)
            let draft = try #require(found.recipes.first)
            #expect(draft.drink.steps == words)
            #expect(draft.drink.items.map(\.name) == ["milk", "espresso", "tahini"])
            #expect(draft.drink.items.last?.amount == addition.1 && draft.drink.items.last?.unit == addition.2)
        }
    }

    @Test func estimatesAndAlternativesStayVerbatimWithoutANumericGuess() throws {
        for amount in ["just over two shots", "about half a teaspoon", "one or two teaspoons",
                       "one teaspoon or two tablespoons", "a couple of scoops", "a heaping spoonful"] {
            let step = "Add \(amount) of vanilla."
            let found = SocialReader.read(source: source, caption: "Seed Latte", supplemental: [
                .init(kind: .speech, position: 1, text: "Add 130 ml milk. Pour 2 shots espresso."),
                .init(kind: .speech, position: 7, text: step)
            ])
            let recipe = try #require(found.recipes.first)
            let dose = try #require(recipe.drink.items.first { $0.name == "vanilla" })
            #expect(dose.amount == nil && dose.unit == amount)
            #expect(recipe.drink.items.compactMap(\.amount) == [130, 2])
            #expect(recipe.drink.steps.last == step && !recipe.isCompleteForSocialSave)
            let ticket = SocialTicket(owner: "guest", source: source, findings: found)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
        }
    }

    @Test func containersDurationsAndOtherServingsCannotSupplyTheMissingDose() throws {
        for step in ["Pour into a 12 ounce serving glass.", "Mix in a mug with 180 ml capacity.",
                     "Stir for exactly two minutes.", "Add 40 ml honey to a different drink.",
                     "Add 70 ml cream to the other recipe."] {
            let found = SocialReader.read(source: source, caption: "Seed Latte", supplemental: [
                .init(kind: .speech, position: 1, text: "Add 130 ml milk. Pour 2 shots espresso."),
                .init(kind: .speech, position: 7, text: step)
            ])
            let recipe = try #require(found.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["milk", "espresso"])
        }
    }

    @Test func anUnsupportedMeasureInTheMethodPreventsDirectConfirmation() throws {
        let step = "Stir in a little less than three spoonfuls of hazelnut butter."
        let found = SocialReader.read(source: source, caption: "Seed Latte", supplemental: [
            .init(kind: .speech, position: 1, text: "Add 130 ml milk. Pour 2 shots espresso."),
            .init(kind: .speech, position: 7, text: step)
        ])
        let recipe = try #require(found.recipes.first)
        #expect(recipe.drink.steps.last == step)
        #expect(recipe.drink.items.compactMap(\.amount) == [130, 2])
        let ticket = SocialTicket(owner: "guest", source: source, findings: found)
        #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
    }

    @Test func anUnrelatedIntroductionCannotDonateItsFinalIngredientToARealRecipe() throws {
        for lead in ["A different drink takes", "The sample pack contains", "I don’t use", "The brand lists"] {
            let caption = "Citrus Tea\n120 ml tea\n15 ml lime juice\nShake well."
            let found = SocialReader.read(source: source, caption: caption + " " + lead + " 2 oz milk and 2 tsp sugar.")
            let draft = try #require(found.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["tea", "lime juice"])
        }
    }

    @Test func qualifiedLaterIngredientsCannotAttachTheirModifierToTheFirstRow() throws {
        for dose in ["about 4 g", "just over 4 g", "one or two scoops"] {
            let action = "Stir 120 ml milk and \(dose) of cocoa."
            let observed = SocialReader.read(source: source, caption: "Morning Mocha", supplemental: [
                .init(kind: .speech, position: 1, text: "Add 2 shots espresso."),
                .init(kind: .speech, position: 5, text: action)
            ])
            let draft = try #require(observed.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["espresso", "milk", "cocoa"])
            #expect(draft.drink.items.map(\.amount) == [2, 120, nil])
            #expect(draft.drink.items.last?.unit == dose)
            #expect(draft.drink.steps.last == action)
        }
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

    private func visualBox(_ text: String, _ y: Double, right: Bool = false) -> RecipeSourceLoader.TextBox {
        .init(text: text, box: CGRect(x: right ? 0.65 : 0.1, y: y, width: 0.24, height: 0.04))
    }

    // Keep the observed columns apart in reading order. Their vertical
    // separation exceeds the ordinary same-row threshold in both directions.
    private func tiltedRows(_ slope: CGFloat, leading: Bool = false) -> [RecipeSourceLoader.TextBox] {
        let names = [visualBox("black tea", 0.68, right: leading), visualBox("pear juice", 0.56, right: leading),
                     visualBox("honey", 0.44, right: leading)]
        let amounts = [visualBox("180 ml", 0.68, right: !leading), visualBox("2 oz", 0.56, right: !leading),
                       visualBox("1 tsp", 0.44, right: !leading)]
        let rows = [visualBox("Pear Tea", 0.86)] + names + amounts + [visualBox("Stir well.", 0.24)]
        return rows.map { row in
            let r = row.box
            func corner(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x, y: y + slope * (x - 0.5))
            }
            let angle = RecipeSourceLoader.TextBox.slope(
                topLeft: corner(r.minX, r.maxY), topRight: corner(r.maxX, r.maxY),
                bottomLeft: corner(r.minX, r.minY), bottomRight: corner(r.maxX, r.minY)
            )
            return .init(text: row.text, box: r.offsetBy(dx: 0, dy: slope * (r.midX - 0.5)), slope: angle)
        }
    }

    private func tiltCanvas() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 400, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        return try #require(context.makeImage())
    }

    @Test func tiltedColumnsNeedObservedEdgesAndAlwaysStayInReview() throws {
        let image = try tiltCanvas()
        for slope: CGFloat in [-0.064, 0.078] {
            for leading in [true, false] {
                let rows = tiltedRows(slope, leading: leading)
                #expect(RecipeSourceLoader.alignedRows(rows) == rows.map(\.text))
                let lines = RecipeSourceLoader.alignedRows(rows, image: image) { column in
                    #expect(column == Array(rows[4...6]).map(\.box))
                    return []
                }
                #expect(lines == ["Pear Tea", "black tea | 180 ml ?", "pear juice | 2 oz ?", "honey | 1 tsp ?", "Stir well."])
                for kind in [SocialEvidence.Kind.frame, .slide] {
                    let result = SocialReader.read(source: source, caption: "", supplemental: [
                        .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                    ])
                    let draft = try #require(result.recipes.first)
                    #expect(draft.drink.items.map(\.name) == ["black tea", "pear juice", "honey"])
                    #expect(draft.drink.items.compactMap(\.amount) == [180, 2, 1])
                    var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                    #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                    ticket.confirm(.whenReady)
                    #expect(ticket.readyIDs(automatic: true).isEmpty)
                }
            }
        }
    }

    @Test func ambiguousTiltAndIncompleteColumnsCannotMoveADose() throws {
        let image = try tiltCanvas()
        let rows = tiltedRows(0.066)
        var sparse = rows, opposed = rows, missing = rows, crowded = rows, allClear = tiltedRows(0)
        for index in rows.indices {
            if index >= 2 { sparse[index].slope = 0 }
            if index >= 4 { opposed[index].slope *= -1 }
            allClear[index].slope = rows[index].slope
        }
        missing.remove(at: 2)
        crowded.append(rows[2])
        for page in [sparse, opposed, missing, crowded] {
            #expect(RecipeSourceLoader.alignedRows(page, image: image) == page.map(\.text))
        }
        #expect(RecipeSourceLoader.alignedRows(allClear, image: image) == RecipeSourceLoader.alignedRows(allClear))
        var disputed = rows
        disputed[5].alternatives = ["2½ oz"]
        #expect(RecipeSourceLoader.alignedRows(disputed, image: image)[2] == "pear juice | ? oz")
    }

    @Test func extraColumnsAndUnpairedRowsCannotBecomeTiltedIngredients() throws {
        let image = try tiltCanvas()
        let rows = tiltedRows(0.066)
        var reversed = rows
        for index in reversed.indices { reversed[index].slope *= -1 }
        var opposed = rows
        opposed[4].slope *= -1
        var neighboring = rows
        for label in rows[1...3] {
            let other = label.box.offsetBy(dx: 0.275, dy: 0.275 * label.slope)
            neighboring.append(.init(text: "salt", box: other, slope: label.slope))
        }
        var spaced = rows
        let gap = rows[1].box.offsetBy(dx: 0, dy: -0.06)
        spaced.insert(.init(text: "ginger", box: gap, slope: rows[1].slope), at: 2)
        var edge = rows
        edge.insert(.init(text: "mint", box: rows[1].box.offsetBy(dx: 0, dy: 0.08)), at: 1)
        var broken = rows
        broken[5] = .init(text: "2 0z", box: rows[5].box, alternatives: ["2 oz"], slope: rows[5].slope)
        for page in [reversed, opposed, neighboring, spaced, edge, broken] {
            #expect(RecipeSourceLoader.alignedRows(page, image: image) == page.map(\.text))
        }
    }

    @Test func alignedColonLabelsKeepExplicitMixedFractionsAndUnitsWithTheirOwnRow() throws {
        let card = [visualBox("Spiced Tea", 0.9), visualBox("black tea:", 0.75), visualBox("milk:", 0.6),
                    visualBox("nutmeg:", 0.45), visualBox("Stir and serve.", 0.3),
                    visualBox("1 dash", 0.45, right: true), visualBox("1 1/2 oz", 0.6, right: true),
                    visualBox("5 3/4 oz", 0.75, right: true)]
        let lines = RecipeSourceLoader.alignedRows(card)
        #expect(lines == ["Spiced Tea", "5 3/4 oz black tea", "1 1/2 oz milk", "1 dash nutmeg", "Stir and serve."])
        for kind in [SocialEvidence.Kind.frame, .slide] {
            let found = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
            ])
            let draft = try #require(found.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["black tea", "milk", "nutmeg"])
            #expect(draft.drink.items.map(\.quantity) == ["5.75 oz", "1.5 oz", "1 dash"])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func detachedMeasuresCannotTurnHeadingsIntoIngredients() {
        for (name, dose) in [("tea:", "1 1/0 oz"), ("Menu:", "10 oz"), ("Ingredients:", "9 oz"),
                             ("Serves:", "2 cups"), ("Price:", "3 oz"), ("Add water:", "8 oz"),
                             ("Recipe:", "2 cups"), ("Total:", "30 g"), ("Location:", "3 oz")] {
            let card = [visualBox(name, 0.7), visualBox("milk:", 0.5),
                        visualBox(dose, 0.7, right: true), visualBox("1 cup", 0.5, right: true)]
            #expect(RecipeSourceLoader.alignedRows(card) == card.map(\.text))
        }
        let single = [visualBox("black tea:", 0.7), visualBox("milk", 0.5),
                      visualBox("5 oz", 0.7, right: true), visualBox("2 oz", 0.5, right: true)]
        #expect(RecipeSourceLoader.alignedRows(single) == single.map(\.text))
        let clear = [visualBox("tea", 0.7), visualBox("milk", 0.5),
                     visualBox("11/16 oz", 0.7, right: true), visualBox("3/2 oz", 0.5, right: true)]
        #expect(RecipeSourceLoader.alignedRows(clear) == ["11/16 oz tea", "3/2 oz milk"])
        let improper = [visualBox("tea", 0.7), visualBox("milk", 0.5),
                        visualBox("15/4 oz", 0.7, right: true), visualBox("10/2 oz", 0.5, right: true)]
        #expect(RecipeSourceLoader.alignedRows(improper) == ["15/4 oz tea", "10/2 oz milk"])
    }

    @Test func aCollapsedMixedFractionIsNeverAssignedOrAppendedAsAStep() throws {
        let card = [visualBox("Ginger Chai", 0.9), visualBox("chai", 0.8), visualBox("cream", 0.7),
                    visualBox("maple syrup", 0.6), visualBox("ginger", 0.5), visualBox("Stir well.", 0.4),
                    visualBox("51/2 oz", 0.8, right: true), visualBox("11/4 oz", 0.7, right: true),
                    visualBox("1 3/4 tsp", 0.6, right: true), visualBox("1/2 tsp", 0.5, right: true)]
        let lines = RecipeSourceLoader.alignedRows(card)
        #expect(lines == ["Ginger Chai", "chai | 51/2 oz", "cream | 11/4 oz",
                          "1 3/4 tsp maple syrup", "1/2 tsp ginger", "Stir well."])
        for kind in [SocialEvidence.Kind.frame, .slide] {
            let found = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
            ])
            let draft = try #require(found.recipes.first)
            #expect(found.cafes.isEmpty && draft.drink.name == "Ginger Chai")
            #expect(draft.drink.items.compactMap(\.amount) == [1.75, 0.5])
            #expect(draft.drink.steps == ["Stir well."])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func widerKitchenUnitsAndSplitQuantitiesStayWithTheirVisualRow() throws {
        typealias Box = RecipeSourceLoader.TextBox
        func box(_ text: String, _ x: Double, _ y: Double) -> Box {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.10, height: 0.04))
        }
        for leading in [true, false] {
            let label = leading ? 0.56 : 0.08
            let amount = leading ? 0.12 : 0.54
            let names = [box("black tea", label, 0.7), box("mint", label, 0.6), box("ice", label, 0.5)]
            let portions = [box("2", amount, 0.60), box("3", amount, 0.50), box("175", amount, 0.70)]
            let units = [box("cubes", amount + 0.15, 0.50), box("milliliters", amount + 0.15, 0.70),
                         box("sprigs", amount + 0.15, 0.60)]
            let joined = [box("3 cubes", amount, 0.50), box("175 milliliters", amount, 0.70),
                          box("2 sprigs", amount, 0.60)]
            for measurements in [portions + units, joined] {
                let card = [visualBox("Mint Iced Tea", 0.85)] + names + measurements + [visualBox("Stir well.", 0.35)]
                let lines = RecipeSourceLoader.alignedRows(card)
                #expect(lines == ["Mint Iced Tea", "175 milliliters black tea", "2 sprigs mint", "3 cubes ice", "Stir well."])
                for kind in [SocialEvidence.Kind.frame, .slide] {
                    let found = SocialReader.read(source: source, caption: "", supplemental: [
                        .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                    ])
                    let draft = try #require(found.recipes.first)
                    #expect(draft.drink.items.map(\.name) == ["black tea", "mint", "ice"])
                    #expect(draft.drink.items.map(\.quantity) == ["175 milliliters", "2 sprigs", "3 cubes"])
                    #expect(draft.drink.steps == ["Stir well."])
                    #expect(!draft.isCompleteForSocialSave)
                }
            }
        }
    }

    @Test func splitDosesNeedUniqueAlignedUnitsAndRealLabels() {
        typealias Box = RecipeSourceLoader.TextBox
        func box(_ text: String, _ x: Double, _ y: Double, _ confidence: Float = 1) -> Box {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.08, height: 0.04), confidence: confidence)
        }
        let names = [visualBox("milk", 0.7), visualBox("sugar", 0.6)]
        let digits = [box("110", 0.5, 0.7), box("10", 0.5, 0.6)]
        let fields = names + digits
        let suffix = [box("ml", 0.62, 0.7), box("g", 0.62, 0.6)]
        #expect(RecipeSourceLoader.alignedRows(fields + suffix) == ["110 ml milk", "10 g sugar"])
        for replacement in [box("g", 0.62, 0.6, 0.4), box("g", 0.62, 0.55), box("g", 0.90, 0.60),
                            box("g", 0.41, 0.60), box("g", 0.73, 0.60), box("9", 0.62, 0.60)] {
            let card = fields + [suffix[0], replacement]
            #expect(RecipeSourceLoader.alignedRows(card) == card.map(\.text))
        }
        let ambiguous = fields + suffix + [box("tea", 0.81, 0.6)]
        #expect(RecipeSourceLoader.alignedRows(ambiguous) == ambiguous.map(\.text))
        let fractions = names + [box("11/2", 0.5, 0.7), box("1/4", 0.5, 0.6)] + suffix
        #expect(RecipeSourceLoader.alignedRows(fractions) == ["milk | 11/2 ml", "1/4 g sugar"])
    }

    @Test func nutritionAndSizesCannotBecomeDetachedIngredients() {
        let amounts = [visualBox("20 g", 0.7, right: true), visualBox("10 g", 0.6, right: true)]
        for pair in [("Dietary fiber", "Sodium"), ("Saturated fat", "Protein"), ("Tall", "Regular")] {
            let panel = [visualBox(pair.0, 0.7), visualBox(pair.1, 0.6)] + amounts
            #expect(RecipeSourceLoader.alignedRows(panel) == panel.map(\.text))
        }
        for header in ["Nutrition Facts", "Supplement Facts", "Serving size", "Menu", "Sizes & prices"] {
            let panel = [visualBox(header, 0.8), visualBox("Sugar", 0.7), visualBox("Protein", 0.6)] + amounts
            #expect(RecipeSourceLoader.alignedRows(panel) == panel.map(\.text))
        }
    }

    @Test func aCoffeeIngredientNameIsDistinctFromAColumnHeading() {
        let labels = [visualBox("cafe molido", 0.7), visualBox("leche", 0.6)]
        let amounts = [visualBox("12 g", 0.7, right: true), visualBox("90 ml", 0.6, right: true)]
        #expect(RecipeSourceLoader.alignedRows(labels + amounts) == ["12 g cafe molido", "90 ml leche"])
    }

    @Test func localizedDoseColumnsRequireAHeadingAndDirections() throws {
        for (title, left, right, units, step) in [
            ("Latte de cacao", "leche", "canela", ["tazas", "pizcas"], "Mezcla y sirve."),
            ("Latte de miel", "lait", "miel", ["tasses", "grammes"], "Mélangez et servez."),
            ("Latte di cocco", "latte", "miele", ["tazze", "cucchiaini"], "Mescolate e servite."),
            ("Latte de manga", "leite", "manga", ["xícaras", "fatias"], "Misture e sirva.")
        ] {
            let columns = [visualBox(left, 0.7), visualBox(right, 0.6),
                           visualBox("3 " + units[1], 0.6, right: true), visualBox("2 " + units[0], 0.7, right: true)]
            let titleOnly = [visualBox(title, 0.8)] + columns
            let methodOnly = columns + [visualBox(step, 0.4)]
            for incomplete in [titleOnly, methodOnly] {
                #expect(RecipeSourceLoader.alignedRows(incomplete) == incomplete.map(\.text))
            }
            let lines = RecipeSourceLoader.alignedRows(titleOnly + [visualBox(step, 0.4)])
            #expect(lines == [title, "2 " + units[0] + " " + left, "3 " + units[1] + " " + right, step])
            let marked = [title, left + " | 2 " + units[0] + " ?", right + " | 3 " + units[1] + " ?", step]
            var unresolved = false
            let evidence = SocialEvidence(kind: .frame, position: 1, text: marked.joined(separator: "\n"))
            let cleaned = SocialRecipeDrafts.visualFractions(evidence, unresolved: &unresolved)
            #expect(unresolved && cleaned == lines.joined(separator: "\n"))
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let found = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                ])
                let draft = try #require(found.recipes.first)
                #expect(draft.drink.items.map(\.name) == [left, right])
                #expect(draft.drink.items.map(\.unit) == units)
                #expect(draft.drink.items.compactMap(\.amount) == [2, 3])
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func anUncertainFractionKeepsItsIngredientAndRequiresReview() throws {
        for kind in [SocialEvidence.Kind.frame, .slide] {
            for unresolved in ["lime juice | 21/3 oz", "21/3 oz lime juice", "lime juice: 21/3 oz"] {
                let card = ["Citrus Tea", "120 ml black tea", unresolved, "1/2 tsp rose syrup",
                            "1 tsp lemon syrup", "2 oz oat milk", "Stir well.", "Pour over ice."]
                let result = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: card.joined(separator: "\n"))
                ])
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["black tea", "lime juice", "rose syrup", "lemon syrup", "oat milk"])
                #expect(draft.drink.items.compactMap(\.amount) == [120, 0.5, 1, 2])
                #expect(draft.drink.items.first { $0.name == "lime juice" }?.unit == "oz")
                #expect(result.draftSource == nil && result.captionRecipe == nil)
                #expect(draft.warnings.contains { $0.contains("fraction") })
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func onlyAmbiguousVisualFractionsAreHeld() throws {
        let heading = "Citrus Tea\n"
        let recipe = heading + "120 ml black tea\n2 1/3 oz lime juice\n13/16 tsp rose syrup\n3/2 oz oat milk\nStir well."
        let literal = recipe.replacingOccurrences(of: "2 1/3", with: "21/3")
        for kind in [SocialEvidence.Kind.frame, .slide, .speech] {
            let result = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: kind == .speech ? literal : recipe)
            ])
            let draft = try #require(result.recipes.first)
            let expected = kind == .speech ? 7.0 : 2 + 1.0 / 3
            #expect(draft.drink.items.compactMap(\.amount) == [120, expected, 0.8125, 1.5])
            #expect(!draft.warnings.contains { $0.contains("fraction") })
        }
        let written = SocialReader.read(source: source, caption: literal)
        let caption = try #require(written.recipes.first)
        #expect(caption.drink.items.compactMap(\.amount) == [120, 7, 0.8125, 1.5])
    }


    @Test func anUncertainRowCannotEndAVisualRecipeEarly() throws {
        for names in [["black tea", "pear nectar", "wildflower honey", "grape juice"],
                      ["chai", "milk", "cane sugar", "mint syrup"]] {
            let card = ["Garden Tea", "130 ml " + names[0], "2 oz " + names[1],
                        names[2] + " | 31/4 tsp", "2 tsp " + names[3], "Stir well."]
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let result = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: card.joined(separator: "\n"))
                ])
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.name) == names)
                #expect(draft.drink.items.compactMap(\.amount) == [130, 2, 2])
                #expect(draft.drink.steps == ["Stir well."])
                #expect(result.draftSource == nil && !draft.isCompleteForSocialSave)
            }
        }
    }


    @Test func aMissingNumberDoesNotLeaveAPartiallyJoinedCard() {
        typealias Box = RecipeSourceLoader.TextBox
        func cell(_ text: String, _ x: Double, _ y: Double) -> Box {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.09, height: 0.035))
        }
        let rows = [
            cell("tea", 0.1, 0.7), cell("milk", 0.1, 0.6), cell("honey", 0.1, 0.5),
            cell("140", 0.6, 0.7), cell("12", 0.6, 0.6),
            cell("ml", 0.75, 0.7), cell("ml", 0.75, 0.6), cell("tsp", 0.75, 0.5)
        ]
        #expect(RecipeSourceLoader.alignedRows(rows) == rows.map(\.text))
        #expect(RecipeSourceLoader.alignedRows(rows + [cell("2", 0.6, 0.5)]) == ["140 ml tea", "12 ml milk", "2 tsp honey"])
    }

    private func competingReadings(_ primary: String, _ alternatives: [String]) -> [String] {
        var reading = visualBox(primary, 0.56, right: true)
        reading.alternatives = alternatives
        return RecipeSourceLoader.alignedRows([
            visualBox("Pine Tea", 0.94), visualBox("green tea", 0.82), visualBox("pine syrup", 0.69),
            visualBox("lime juice", 0.56), visualBox("mint syrup", 0.43), visualBox("Stir well.", 0.2),
            visualBox("180 ml", 0.82, right: true), visualBox("3 tsp", 0.69, right: true), reading,
            visualBox("1 tsp", 0.43, right: true)
        ])
    }

    @Test func uncertainVisualDosesNeverAdoptAlternativeNumbersOrUnits() throws {
        for (primary, alternates, amount, unit) in [
            ("7 tsp", ["/7 tsp", "ALTERNATE_TEST_ONLY"], Optional<Double>.none, "tsp"),
            ("3/4 oz", ["3/ oz", "ALTERNATE_TEST_ONLY"], nil, "oz"),
            ("18 ml", ["18ml", "⅛ ml"], nil, "ml"),
            ("6 t5p", ["6 tsp", "ALTERNATE_TEST_ONLY"], 6, "")
        ] {
            let lines = competingReadings(primary, alternates)
            #expect(!lines.contains { $0.contains("ALTERNATE_TEST_ONLY") })
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let result = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                ])
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["green tea", "pine syrup", "lime juice", "mint syrup"])
                let item = try #require(draft.drink.items.first { $0.name == "lime juice" })
                #expect(item.amount == amount && item.unit == unit)
                #expect(draft.drink.steps == ["Stir well."])
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                ticket.minimize()
                let data = try JSONEncoder().encode(ticket)
                let stored = String(decoding: data, as: UTF8.self)
                #expect(!stored.contains("ALTERNATE_TEST_ONLY") && !stored.contains("\"alternatives\":") &&
                        !stored.contains(" | ?") && !stored.contains("\"confidence\":"))
                let restored = try JSONDecoder().decode(SocialTicket.self, from: data)
                #expect(restored.valid && restored.readyIDs(automatic: true).isEmpty)
                #expect(restored.draftForConfirmation == nil && restored.captionForConfirmation == nil)
                #expect(restored.findings.recipes.first?.drink.items == draft.drink.items)
            }
        }
    }

    @Test func aRivalWithExtraOrChangedDigitsAsksForReviewWithoutErasingTheOriginalDose() throws {
        for (number, unit, other) in [(47, "ml", "49 ML"), (4, "drops", "41 drops"), (165, "g", "155g"),
                                      (7, "tsp", "7% tsp")] {
            let dose = "\(number) \(unit)"
            let lines = competingReadings(dose, [other, dose.uppercased()])
            #expect(lines[3] == "lime juice | \(dose) ?")
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let result = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                ])
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["green tea", "pine syrup", "lime juice", "mint syrup"])
                let item = try #require(draft.drink.items.first { $0.name == "lime juice" })
                #expect(item.amount == Double(number) && item.unit == unit)
                #expect(draft.drink.steps == ["Stir well."])
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                ticket.minimize()
                let data = try JSONEncoder().encode(ticket)
                let restored = try JSONDecoder().decode(SocialTicket.self, from: data)
                #expect(restored.valid && restored.readyIDs(automatic: true).isEmpty)
                #expect(restored.draftForConfirmation == nil && restored.captionForConfirmation == nil)
                #expect(restored.findings.recipes.first?.drink.items == draft.drink.items)
            }
        }
        for (value, other) in [("356 ml", "36ml"), ("84 g", "4g"), ("20 g", "23 ml"), ("7 ml", "7% g"),
                               ("8 ml", "08ml"), ("4.5 oz", "45 oz"), ("2 3/4 tsp", "23 tsp")] {
            #expect(competingReadings(value, [other, value])[3] == value + " lime juice")
        }
    }

    @Test func aCloserLookCanChallengeAnIntegerWithoutRestoringAnUnreliableOne() {
        let labels = [visualBox("tea", 0.72), visualBox("honey", 0.54), visualBox("milk", 0.36)]
        let first = visualBox("140 ml", 0.72, right: true), last = visualBox("70 ml", 0.36, right: true)
        var middle = visualBox("42 g", 0.54, right: true)
        middle.alternatives = ["42 g", "42g"]
        let rows = labels + [first, middle, last]
        func read(_ text: String, _ y: Double = 0.54) -> String {
            RecipeSourceLoader.alignedRows(rows) { _ in [visualBox(text, y, right: true)] }[1]
        }
        #expect(read("4 g") == "honey | 42 g ?")
        #expect(read("42 % g") == "honey | 42 g ?")
        #expect(read("51 G") == "honey | 42 g ?")
        #expect(read("4 ml") == "42 g honey")
        #expect(read("4 g", 0.72) == "42 g honey")
        #expect(read("042g") == "42 g honey")
        middle.alternatives = ["42g", "47g"]
        let uncertain = RecipeSourceLoader.alignedRows(labels + [first, middle, last]) { _ in
            [visualBox("4 ½ g", 0.54, right: true)]
        }
        #expect(uncertain[1] == "honey | ? g")
    }

    // Render just the measured row. Supply observations separately so a
    // change in Vision's first choice cannot turn a test into a no-op.
    private func doseCard(_ printed: String, read: String, inverse: Bool = false, alternatives: [String] = [],
                          moveInk: Bool = false, size: CGFloat = 44) throws -> [String] {
        let canvas = try #require(CGContext(data: nil, width: 720, height: 440, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        canvas.setFillColor(gray: inverse ? 0 : 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 720, height: 440))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: printed, attributes: [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue" as CFString, size, nil),
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): CGColor(gray: inverse ? 1 : 0, alpha: 1)
        ]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        canvas.textPosition = CGPoint(x: 468 - bounds.minX, y: (moveInk ? 370 : 220) - bounds.midY)
        CTLineDraw(line, canvas)
        let box = CGRect(x: 0.65, y: 0.5 - bounds.height / 880, width: bounds.width / 720, height: bounds.height / 440)
        let dose = RecipeSourceLoader.TextBox(text: read, box: box, alternatives: alternatives)
        let rows = [visualBox("Pear Tea", 0.9), visualBox("black tea", 0.68), visualBox("pear juice", 0.48),
                    visualBox("honey", 0.28), visualBox("Stir well.", 0.1),
                    visualBox("180 ml", 0.68, right: true), dose, visualBox("1 tsp", 0.28, right: true)]
        let image: CGImage = try #require(canvas.makeImage())
        return RecipeSourceLoader.alignedRows(rows, image: image)
    }

    @Test func reviewedVisualMeasuresKeepTheWholeAmountOutOfTheIngredientName() throws {
        let readings: [(String, Double)] = [
            ("1.75 oz", 1.75), ("0,625 oz", 0.625), ("3/4 oz", 0.75), ("1 1/2 oz", 1.5), ("3½ oz", 3.5)
        ]
        for (dose, expected) in readings {
            let lines = ["Pear Tea", "black tea | 180 ml ?", "pear juice | \(dose) ?", "honey | 1 tsp ?", "Stir well."]
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let evidence = SocialEvidence(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                var unresolved = false
                let cleaned = SocialRecipeDrafts.visualFractions(evidence, unresolved: &unresolved)
                #expect(unresolved && cleaned.contains("\(dose) pear juice") && !cleaned.contains("|"))
                let result = SocialReader.read(source: source, caption: "", supplemental: [evidence])
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["black tea", "pear juice", "honey"])
                #expect(draft.drink.items.compactMap(\.amount) == [180, expected, 1])
                #expect(draft.drink.items.map(\.unit) == ["ml", "oz", "tsp"])
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func markedFractionsKeepAmbiguityAndLeaveUnrelatedTextAlone() {
        for text in ["11/2", "31/4", "1,000"] {
            var unresolved = false
            let image = SocialEvidence(kind: .frame, position: 1, text: "maple syrup | \(text) tsp ?")
            let cleaned = SocialRecipeDrafts.visualFractions(image, unresolved: &unresolved)
            #expect(unresolved && cleaned == "?tsp maple syrup")
        }
        for text in ["pear juice | 1/0 oz ?", "pear juice | 3.5.2 oz ?", "pear juice | 1.5 oz"] {
            var unresolved = false
            let image = SocialEvidence(kind: .slide, position: 1, text: text)
            #expect(SocialRecipeDrafts.visualFractions(image, unresolved: &unresolved) == text)
            #expect(!unresolved)
        }
        var unresolved = false
        let speech = SocialEvidence(kind: .speech, position: 1, text: "pear juice | 1.75 oz ?")
        #expect(SocialRecipeDrafts.visualFractions(speech, unresolved: &unresolved) == speech.text)
        #expect(!unresolved)
    }

    @Test func aPrintedFractionCanChallengeAnOtherwiseAgreedInteger() throws {
        for (printed, read, number) in [("3½ tbsp", "3 tbsp", 3.0), ("⅔ oz", "23 oz", 23.0)] {
            for inverse in [false, true] {
                // Some font sizes join the numerator and slash. A joined
                // mark may be inconclusive. Never synthesize a correction.
                var flagged: [String]?
                for size in stride(from: CGFloat(20), through: 68, by: 12) {
                    let rows = try doseCard(printed, read: read, inverse: inverse, alternatives: [read, read], size: size)
                    if rows[2] == "pear juice | \(read) ?" {
                        flagged = rows
                    } else {
                        #expect(rows[2] == "\(read) pear juice")
                    }
                }
                let lines = try #require(flagged, "Expected a visible fraction in \(printed), inverse \(inverse)")
                for kind in [SocialEvidence.Kind.frame, .slide] {
                    let result = SocialReader.read(source: source, caption: "", supplemental: [
                        .init(kind: kind, position: 1, text: lines.joined(separator: "\n"))
                    ])
                    let draft = try #require(result.recipes.first)
                    #expect(draft.drink.items.map(\.name) == ["black tea", "pear juice", "honey"])
                    #expect(draft.drink.items.compactMap(\.amount) == [180, number, 1])
                    var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                    #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                    ticket.confirm(.whenReady)
                    #expect(ticket.readyIDs(automatic: true).isEmpty)
                }
            }
        }
    }

    @Test func inkEvidenceIsLocalToWholeNumbersAndCannotRecoverAWithheldAmount() throws {
        for clear in ["47 ml", "2 cups", "1.25 tsp", "3½ tbsp"] {
            let lines = try doseCard(clear, read: clear)
            #expect(lines[2] == clear + " pear juice")
        }
        let away = try doseCard("3½ tbsp", read: "3 tbsp", moveInk: true)
        #expect(away[2] == "3 tbsp pear juice")
        let disputed = try doseCard("3½ tbsp", read: "3 tbsp", alternatives: ["3½ tbsp"])
        #expect(disputed[2] == "pear juice | ? tbsp")
    }

    @Test func harmlessDifferencesDoNotOverrideClearVisualDoses() {
        for (value, alternatives) in [
            ("8 ml", ["8ml", "8 mL"]), ("9 oz", ["9 OZ", "9oz"]), ("½ tsp", ["1/2 tsp", "½tsp"]),
            ("2 1/3 oz", ["2⅓ oz", "2 1/3 OZ"]), ("10 ml", ["1/2 g", "ALTERNATE_TEST_ONLY"])
        ] {
            #expect(competingReadings(value, alternatives)[3] == value + " lime juice")
        }
    }

    @Test func anUnclearUnitNeedsAnIndependentReadingOfTheSameNumber() {
        let source = "5 m1"
        for alternatives in [[], ["5 miles"], ["3 ml"], ["5 m1", "4 ml", "5 ml"]] {
            let lines = competingReadings(source, alternatives)
            #expect(lines.contains(source) && lines.contains("lime juice"))
            #expect(!lines.contains { $0.contains(" | ") })
        }
        let supported = competingReadings(source, ["5 ml"])
        #expect(supported.contains("lime juice | 5 ?"))
        #expect(!supported.contains("5 ml lime juice"))
    }

    @Test func aSplitNumberStillNeedsAFractionCheck() {
        typealias Box = RecipeSourceLoader.TextBox
        func cell(_ text: String, _ x: Double, _ y: Double, _ alternatives: [String] = []) -> Box {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.08, height: 0.04), alternatives: alternatives)
        }
        let boxes = [cell("chai", 0.15, 0.8), cell("oat milk", 0.15, 0.6), cell("honey", 0.15, 0.4),
                     cell("180", 0.54, 0.8), cell("25", 0.54, 0.6, ["25", "2½"]),
                     cell("1", 0.54, 0.4), cell("ml", 0.70, 0.8), cell("oz", 0.70, 0.6), cell("tsp", 0.70, 0.4)]
        #expect(RecipeSourceLoader.alignedRows(boxes) == ["180 ml chai", "oat milk | ? oz", "1 tsp honey"])
    }

    @Test func aSecondViewCanChallengeAnIntegerOnlyOnTheSameLineAndUnit() throws {
        let rows = [
            visualBox("Orchard Tea", 0.9), visualBox("apple juice", 0.74), visualBox("mint syrup", 0.58),
            visualBox("iced tea", 0.42), visualBox("Shake with ice.", 0.20),
            visualBox("120 ml", 0.74, right: true), visualBox("25 oz", 0.58, right: true),
            visualBox("90 ml", 0.42, right: true)
        ]
        let original = RecipeSourceLoader.alignedRows(rows)
        #expect(original.contains("25 oz mint syrup"))
        let fraction = visualBox("2 ½ OZ", 0.582, right: true)
        let corrected = RecipeSourceLoader.alignedRows(rows) { column in
            #expect(column.count == 3)
            return [fraction]
        }
        #expect(corrected.contains("mint syrup | ? oz"))
        for unrelated in [[], [visualBox("½ oz", 0.74, right: true)], [visualBox("½ oz", 0.58)],
                          [visualBox("½ cup", 0.58, right: true)], [visualBox("25oz", 0.58, right: true)],
                          [fraction, visualBox("1½ oz", 0.58, right: true)]] {
            #expect(RecipeSourceLoader.alignedRows(rows) { _ in unrelated } == original)
        }
        for kind in [SocialEvidence.Kind.slide, .frame] {
            let reading = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: corrected.joined(separator: "\n"))
            ])
            let draft = try #require(reading.recipes.first)
            let item = try #require(draft.drink.items.first(where: { $0.name == "mint syrup" }))
            #expect(item.unit == "oz" && item.amount == nil)
            var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func shortenedReadingsOfADetachedNumberDoNotEraseTheColumn() {
        let names = [visualBox("tea", 0.8), visualBox("milk", 0.6), visualBox("mint", 0.4)]
        func cell(_ text: String, _ x: Double, _ y: Double, _ alternatives: [String] = []) -> RecipeSourceLoader.TextBox {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.08, height: 0.04), alternatives: alternatives)
        }
        var values = [cell("192", 0.56, 0.8, ["19", "92"]), cell("40", 0.56, 0.6, ["4", "0"]),
                      cell("83", 0.56, 0.4, ["3", "8"])]
        let units = [cell("ml", 0.71, 0.8), cell("ml", 0.71, 0.6), cell("g", 0.71, 0.4)]
        let result = RecipeSourceLoader.alignedRows(names + values + units)
        #expect(result == ["192 ml tea", "40 ml milk", "83 g mint"])
        values[2].alternatives = ["8⅓", "8 3"]
        #expect(RecipeSourceLoader.alignedRows(names + values + units).last == "mint | ? g")
    }

    @Test func theColumnCheckSkipsOrdinaryTextAndRunsAtMostOncePerCard() {
        let names = [visualBox("juice", 0.8), visualBox("honey", 0.6), visualBox("milk", 0.4)]
        let values = [visualBox("40 ml", 0.8, right: true), visualBox("1 tsp", 0.6, right: true),
                      visualBox("120 ml", 0.4, right: true)]
        var count = 0
        for boxes in [names, values, names + [values[0]], names + [visualBox("Cafe", 0.6)]] {
            _ = RecipeSourceLoader.alignedRows(boxes) { _ in count += 1; return [] }
        }
        #expect(count == 0)
        _ = RecipeSourceLoader.alignedRows(names + values) { _ in count += 1; return [] }
        #expect(count == 1)
    }

    @Test func incompleteSlashesAndConsistentCompetingDosesNeedReview() {
        for (value, other) in [("2 oz", ["/ oz"]), ("35 oz", ["25oz", "25 OZ"]),
                               ("2¼ oz", ["2½ Oz", "2½oz"])] {
            let lines = competingReadings(value, other)
            #expect(lines[3] == "lime juice | ? oz")
        }
        for (value, other) in [("5 oz", ["6oz", "5 OZ"]), ("1/2 oz", ["½oz", "½ oz"]),
                               ("7 oz", ["07oz", "07 Oz"]), ("8 oz", ["8oz", "8 oz"])] {
            #expect(competingReadings(value, other)[3] == value + " lime juice")
        }
    }

    @Test func aPartialSlashDoesNotContradictAnExplicitFractionGlyph() {
        for (value, alternate) in [("¼ oz", "/ oz"), ("⅔ oz", "/3 oz"), ("1⅓ oz", "1/ oz")] {
            #expect(competingReadings(value, [alternate])[3] == value + " lime juice")
        }
        #expect(competingReadings("1¼ oz", ["3¼ oz", "3¼oz"])[3] == "lime juice | ? oz")
    }

    @Test func aSplitVoteOverAVisualAmountKeepsTheIngredientForReview() throws {
        for (dose, others, disputed) in [("9 oz", ["1 OZ", "5oz"], true), ("6 oz", ["l oz", "L oz"], true),
                                         ("4¼ oz", ["4¼oz", "4/ oz"], false), ("2⅝ oz", ["/ oz", "2/ oz"], false)] {
            let lines = competingReadings(dose, others)
            #expect(lines[3] == (disputed ? "lime juice | ? oz" : "lime juice | \(dose) ?"))
            let reading = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: .slide, position: 1, text: lines.joined(separator: "\n"))
            ])
            let draft = try #require(reading.recipes.first)
            let ingredient = try #require(draft.drink.items.first(where: { $0.name == "lime juice" }))
            #expect(ingredient.unit == "oz")
            #expect(ingredient.amount == (disputed ? nil : RecipePortion.parse(dose + " juice").amount))
            var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        for (dose, others) in [("2 oz", ["02 oz", "9 oz"]), ("9 oz", ["1 g", "5 oz"]),
                               ("2 oz", ["A oz", "2oz"]), ("3¼ oz", ["3 ¼oz", "3¼ OZ"])] {
            #expect(competingReadings(dose, others)[3] == dose + " lime juice")
        }
    }

    @Test func differentFractionsOrBrokenDigitsCanDisputeAnAmount() throws {
        for (value, others, expected) in [("2½ oz", ["½ oz", "2½oz"], 2.5), ("⅝ oz", ["¼ oz", "% oz"], 0.625)] {
            let lines = competingReadings(value, others)
            #expect(lines[3] == "lime juice | \(value) ?")
            let reading = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: .frame, position: 1, text: lines.joined(separator: "\n"))
            ])
            let draft = try #require(reading.recipes.first)
            #expect(draft.drink.items.first(where: { $0.name == "lime juice" })?.amount == expected)
            var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        for (value, others) in [("27 oz", ["7 oz", "2 oz"]), ("345 oz", ["3 45 oz", "3 oz"])] {
            #expect(competingReadings(value, others)[3] == "lime juice | ? oz", "\(value)")
        }
        for (value, others) in [("27 oz", ["27oz", "2 oz"]), ("2⅓ oz", ["2⅓oz", "⅓ g"]),
                                ("3⅛ oz", ["3 ⅛ oz", "3 ⅛oz"]), ("8¾ oz", ["8 ¾oz", "8 ¾ OZ"]),
                                ("39 oz", ["3 9 oz", "39oz"]), ("10 oz", ["1 oz", "10 oz"])] {
            #expect(competingReadings(value, others)[3] == value + " lime juice", "\(value)")
        }
    }

    @Test func anUnreadableUnitCannotHideAnUnmatchedRow() throws {
        let start = ["Citrus Black Tea", "120 ml black tea", "3 tsp sugar", "40 ml oat milk"]
        for kind in [SocialEvidence.Kind.frame, .slide] {
            for gap in [["peach juice", "4 0z"], ["lemon syrup", "* tsp"], ["honey", "k oz"],
                        ["milk", "½ 0Z"], ["peach juice", "3", "½2", "oz"],
                        ["almond milk", "€ 1b"], ["ginger juice", "# 0g"]] {
                var card = start
                card.insert(contentsOf: gap, at: 2)
                let text = (card + ["Stir until combined."]).joined(separator: "\n")
                let reading = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: text)
                ])
                let recipe = try #require(reading.recipes.first)
                #expect(recipe.drink.items.allSatisfy { $0.amount != 4 && $0.amount != 0.5 })
                var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(gap)")
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aFinalDamagedRowOnACardStaysInReview() throws {
        for kind in [SocialEvidence.Kind.frame, .slide] {
            let card = ["Citrus Iced Tea", "25 ml orange juice", "1 tsp honey", "120 ml black tea",
                        "2 tsp sugar", "5 ml lime juice", "vanilla syrup", "$ 0z", "Stir to combine."]
            let reading = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 0, text: card.joined(separator: "\n"))
            ])
            let recipe = try #require(reading.recipes.first)
            #expect(recipe.drink.items.count >= 4)
            #expect(recipe.drink.items.allSatisfy { $0.name != "vanilla syrup" || $0.amount == nil })
            var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aBrokenIngredientListOnlyChangesConfirmationWhenTheGapBelongsToThisCard() throws {
        let title = "Sunset Spritz"
        let rows = ["145 ml pomegranate juice", "2 tsp honey", "40 ml cold brew", "6 drops lime juice"]
        let finish = ["Stir gently.", "Serve chilled."]
        let plain = ([title] + rows + finish).joined(separator: "\n")
        let damage = ["sparkling water", "20", "ml"]
        for kind in [SocialEvidence.Kind.frame, .slide] {
            let clean = SocialReader.read(source: source, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: plain)
            ])
            let original = try #require(SocialTicket(owner: "guest", source: source, findings: clean).draftForConfirmation)
            for (offset, gap) in [(2, damage), (1, ["1/2"]), (2, ["1/2"])] {
                var partial = rows
                partial.insert(contentsOf: gap, at: offset)
                let text = ([title] + partial + finish).joined(separator: "\n")
                let reading = SocialReader.read(source: source, caption: "", supplemental: [
                    .init(kind: kind, position: 1, text: text)
                ])
                let draft = try #require(reading.recipes.first)
                // An existing photo check can already stop the list at a
                // detached amount. Keep that warning and the original rows.
                let existingHold = kind == .slide && offset == 2 && gap == ["1/2"]
                let expected = existingHold ? Array(original.drink.items.prefix(offset)) : original.drink.items
                #expect(draft.warnings.contains(existingHold ? "Check the extra amounts in the post against the ingredients." :
                    "Check the ingredient list against the original post."))
                #expect(draft.drink.items.map(\.quantity) == expected.map(\.quantity))
                #expect(draft.drink.items.map(\.name) == expected.map(\.name))
                var ticket = SocialTicket(owner: "guest", source: source, findings: reading)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                ticket.minimize()
                let restored = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
                #expect(restored.valid && restored.readyIDs(automatic: true).isEmpty)
                #expect(restored.draftForConfirmation == nil && restored.captionForConfirmation == nil)
                #expect(restored.findings.recipes.first?.drink.items == draft.drink.items)
            }

            for other in [plain, plain + "\nsparkling water", plain.replacingOccurrences(of: rows[2], with: "Serves 1\n" + rows[2])] {
                var result = clean
                SocialRecipeDrafts.checkReadings(in: &result, evidence: [
                    .init(kind: kind, position: 1, text: other)
                ])
                #expect(SocialTicket(owner: "guest", source: source, findings: result).draftForConfirmation != nil)
            }
        }
    }
}
#endif
