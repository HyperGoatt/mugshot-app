#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialDoseRevisionTests {
    private let source = "https://www.instagram.com/reel/UnitCorrection/"
    private let caption = "Bramble Latte\n45 ml espresso\n150 ml milk\n2 tsp cherry syrup\nMix well."

    private func ticket(_ notes: [String], kind: SocialEvidence.Kind = .speech) -> SocialTicket {
        let evidence = notes.enumerated().map {
            SocialEvidence(kind: kind, position: $0.offset + 6, text: $0.element)
        }
        let findings = SocialReader.read(source: source, caption: caption, supplemental: evidence)
        return SocialTicket(owner: "guest", source: source, findings: findings)
    }

    @Test func conflictingDoseNeedsReviewAndKeepsTheWrittenList() throws {
        for line in ["Replace 2 tsp cherry syrup with 3 tsp.", "Cherry syrup should be 3 instead of 2.",
                     "Ignore the 2 teaspoons of cherry syrup on screen.", "The amount of cherry syrup is 3 teaspoons."] {
            var share = ticket([line])
            let recipe = try #require(share.findings.recipes.first)
            #expect(recipe.warnings.count == 2)
            #expect(recipe.warnings.contains { $0.contains("cherry syrup") })
            let portion = try #require(recipe.drink.items.first { $0.name == "cherry syrup" })
            #expect(portion.amount == 2)
            #expect(portion.unit == "tsp")
            #expect(share.captionForConfirmation == nil)
            #expect(share.draftForConfirmation == nil)
            share.confirm(.whenReady)
            share.minimize()
            let restored = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(share))
            #expect(restored.valid)
            #expect(restored.selectedIDs.isEmpty)
            #expect(restored.readyIDs(automatic: true).isEmpty)
            #expect(restored.findings.recipes.first?.warnings == recipe.warnings)
        }
    }

    @Test func consistentOrUnrelatedNotesKeepTheShortcut() {
        for line in ["Cherry syrup should be 2 instead of 3.", "Swap 2 tsp cherry syrup for 10 ml.",
                     "If doubling, replace 2 tsp cherry syrup with 4 tsp.", "Replace 2 tsp berry puree with 3 tsp.",
                     "For the other drink:\nChange 2 tsp cherry syrup to 3 tsp.",
                     "Change 2 tsp cherry syrup to 3 tsp\nif the cup is larger."] {
            let share = ticket([line])
            #expect(share.draftForConfirmation != nil || share.captionForConfirmation != nil)
        }
    }

    @Test func nearbyConditionsCannotApplyToAnotherServing() {
        for notes in [["For another serving:", "Change 2 tsp cherry syrup to 3 tsp."],
                      ["Cherry syrup should be 3 instead of 2", "if the cup is larger."]] {
            let share = ticket(notes, kind: .frame)
            #expect(share.draftForConfirmation != nil || share.captionForConfirmation != nil)
        }
    }
}

struct SocialCorrectionWarningTests {
    private let source = "https://www.instagram.com/reel/UnitCorrections/"

    private func ticket(_ unit: String, notes: [String]) -> SocialTicket {
        let caption = "Willow Latte\n45 ml espresso\n5 oz steamed milk\n1 \(unit) pear syrup\n1 \(unit) maple syrup\nStir well."
        let evidence = notes.enumerated().map {
            SocialEvidence(kind: .speech, position: 6 + $0.offset * 8, text: $0.element)
        }
        let findings = SocialReader.read(source: source, caption: caption, supplemental: evidence)
        return SocialTicket(owner: "guest", source: source, findings: findings)
    }

    @Test func spokenUnitsDoNotDuplicateOneCorrection() throws {
        for (unit, word) in [("tsp", "teaspoons"), ("tbsp", "tablespoons"), ("ml", "millilitres"), ("g", "grams")] {
            var share = ticket(unit, notes: ["Correction: 3 \(word) pear syrup.", "Correction: 3 \(unit) pear syrup."])
            let draft = try #require(share.findings.recipes.first)
            #expect(draft.drink.items.first { $0.name == "pear syrup" }?.quantity == "1 \(unit)")
            let conflicts = draft.warnings.filter { $0.hasPrefix("Check pear syrup. The post mentions ") }
            #expect(conflicts.count == 1)
            #expect(conflicts.first?.contains("1 \(unit) and 3 ") == true)
            #expect(share.captionForConfirmation == nil && share.draftForConfirmation == nil)
            share.confirm(.whenReady)
            share.minimize()
            let saved = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(share))
            #expect(saved.valid && saved.readyIDs(automatic: true).isEmpty)
            #expect(saved.findings.recipes.first?.warnings == draft.warnings)
        }
    }

    @Test func distinctDosesAndIngredientsKeepTheirOwnWarnings() throws {
        let share = ticket("tsp", notes: ["Correction: 3 teaspoons pear syrup.", "Correction: 3.5 teaspoons pear syrup.",
                                          "Correction: 3 tablespoons pear syrup.", "Correction: 3 teaspoons maple syrup."])
        let draft = try #require(share.findings.recipes.first)
        let conflicts = draft.warnings.filter { $0.contains(". The post mentions ") }
        #expect(conflicts.count == 4)
        #expect(conflicts.contains("Check pear syrup. The post mentions 1 tsp and 3 teaspoons."))
        #expect(conflicts.contains("Check pear syrup. The post mentions 1 tsp and 3.5 teaspoons."))
        #expect(conflicts.contains("Check pear syrup. The post mentions 1 tsp and 3 tablespoons."))
        #expect(conflicts.contains("Check maple syrup. The post mentions 1 tsp and 3 teaspoons."))
    }
}

struct SocialRecipeDraftTests {
    @Test func anIngredientCanBeCorrectedWithoutGivingANewAmount() throws {
        let source = "https://www.instagram.com/reel/HarvestTea/"
        let caption = "Recipe: Autumn Tea\n1 cup green tea\n2 tsp apricot puree\n40 ml oat milk\nStir and serve."
        for message in ["Correction: mango puree, not apricot puree.", "I got the oat milk wrong.",
                        "Oops, I changed to soy milk.", "Sorry, instead of grains, use almond milk."] {
            let note = SocialEvidence(kind: .speech, position: 20, text: message)
            let result = SocialReader.read(source: source, caption: caption, supplemental: [note])
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["green tea", "apricot puree", "oat milk"])
            #expect(recipe.drink.items.map(\.quantity) == ["1 cup", "2 tsp", "40 ml"])
            let ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            #expect(ticket.selectedIDs.isEmpty)
        }
        for line in ["I got the box wrong.", "Oops, the price of soy milk went up.", "Sorry about the noise.",
                     "Would you use almond milk instead of cream?", "Correction: the mug, not the glass."] {
            let note = SocialEvidence(kind: .frame, position: 4, text: line)
            let draft = try #require(SocialReader.read(source: source, caption: caption, supplemental: [note]).recipes.first)
            #expect(!draft.warnings.contains { $0.contains("later directions") })
        }
    }

    @Test func aPriorPostStillNeedsReviewWithoutClaimingAnErrorInThisServing() throws {
        let source = "https://www.instagram.com/reel/LooseNotes/"
        let caption = "Recipe: Garden Tea\n100 ml tea\n1 tsp honey\nStir well."
        let other = SocialEvidence(kind: .speech, position: 3, text: "The measurements in my last video were incorrect.")
        let current = SocialEvidence(kind: .speech, position: 5, text: "The amounts in this post are wrong.")
        for notes in [[other], [current], [other, current]] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: notes)
            let serving = try #require(result.recipes.first)
            #expect(serving.drink.items.map(\.quantity) == ["100 ml", "1 tsp"])
            #expect(!serving.warnings.isEmpty)
            #expect(serving.warnings.contains { $0.contains("mentions a correction") } == (notes.last?.position == 5))
            let ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil && ticket.selectedIDs.isEmpty)
        }
    }

    @Test func withdrawnOrDisputedTitlesStillMatchAfterRestoringTheFirstLine() throws {
        let source = "https://www.instagram.com/reel/SameServing/"
        let body = "Maple\nLatte\n40 ml espresso\n10 ml maple syrup\n140 ml milk\nStir well."
        let card = SocialEvidence(kind: .frame, position: 4, text: body)
        for line in ["I withdraw my Maple Latte recipe.", "Do not use the Maple Latte recipe."] {
            let note = SocialEvidence(kind: .speech, position: 12, text: line)
            let result = SocialReader.read(source: source, caption: "", supplemental: [card, note])
            #expect(result.recipes.isEmpty)
        }
        for line in ["The Maple Latte measurements are wrong.", "I got the proportions wrong."] {
            let note = SocialEvidence(kind: .speech, position: 12, text: line)
            let result = SocialReader.read(source: source, caption: "", supplemental: [card, note])
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name == "Maple Latte")
            let ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        }
    }

    @Test func measuredNamesCanSupportTwoLinesOnTheSameTitleCard() throws {
        let source = "https://www.instagram.com/reel/WrapCard/"
        let heading = "Lemon Zest\nIced Tea"
        let steps = "120 ml black tea\n1 tsp lemon zest\n2 tsp honey\nShake over ice."
        let whole = heading + "\n" + steps
        for (caption, media) in [
            (whole, [SocialEvidence]()),
            ("", [.init(kind: .slide, position: 1, text: whole)]),
            ("", [.init(kind: .frame, position: 0, text: heading), .init(kind: .frame, position: 3, text: steps)])
        ] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: media)
            let serving = try #require(result.recipes.first)
            #expect(result.recipes.count == 1)
            #expect(serving.drink.name == "Lemon Zest Iced Tea")
            #expect(serving.drink.items.compactMap(\.amount).count == 3)
            #expect(serving.drink.steps.last?.contains("Shake") == true)
        }
    }

    @Test func aMeasuredWordAloneCannotRenameAnUnrelatedCard() {
        let source = "https://www.instagram.com/reel/SeparateCards/"
        let body = "Latte\n60 ml espresso\n1 tbsp fig syrup\n2 tsp honey\n120 ml milk\nStir well."
        func titles(_ first: String, _ second: String = "", caption: String = "") -> [String] {
            let frames = [first, second].enumerated().compactMap { i, text in
                text.isEmpty ? nil : SocialEvidence(kind: .frame, position: i + 1, text: text)
            }
            return SocialReader.read(source: source, caption: caption, supplemental: frames).recipes.map(\.drink.name)
        }
        #expect(titles("Fig", body) == ["Latte"])
        #expect(titles("Fig\n\n" + body) == ["Latte"])
        #expect(titles("Fig\n" + body, caption: "Latte") == ["Latte"])
        #expect(titles("Fig\n" + body, "Honey\nLatte") != ["Fig Latte"])
        #expect(titles("For you\n" + body) == ["Latte"])
        #expect(titles("Floral\n" + body) == ["Latte"])
        #expect(titles("Latte\n" + body) != ["Latte Latte"])
    }

    @Test func extraMeasuredClausesChallengeOnlyTheProposedIngredientList() throws {
        let source = "https://www.instagram.com/reel/ImaginedRecipe/"
        let caption = "Sage Latte\n60 ml brewed coffee\n120 ml soy milk\n15 ml rose syrup\nWhisk until smooth."
        func read(_ media: [SocialEvidence]) -> SocialTicket {
            let findings = SocialReader.read(source: source, caption: caption, supplemental: media)
            return SocialTicket(owner: "guest", source: source, findings: findings)
        }
        for kind in [SocialEvidence.Kind.frame, .speech] {
            for text in ["Shake for 20 seconds then add 1 tsp ginger juice.",
                         "To finish, drizzle in 4 grams cacao powder.",
                         "I like to add half a teaspoon of cardamom.",
                         "60 ml coffee then one tablespoon of vanilla syrup.",
                         "Next, I drop in 2 g wildflower honey.", "I add another 15 ml rose syrup."] {
                var ticket = read([.init(kind: kind, position: 2, text: text)])
                let draft = try #require(ticket.findings.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["brewed coffee", "soy milk", "rose syrup"])
                #expect(draft.drink.items.map(\.amount) == [60, 120, 15])
                #expect(draft.drink.steps == ["Whisk until smooth."])
                #expect(!draft.isCompleteForSocialSave)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                #expect(!draft.warnings.contains { $0.contains(text) })
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
            for text in ["I like to add 1/2 cup of soy milk.", "I like to add 3 tsp rose syrup.",
                         "I like to add 60 ml coffee.", "Heat to 80 C and whisk for 20 seconds.",
                         "Use a 12 oz coffee mug.", "This recipe yields 2 cups.",
                         "I usually order it with 8 ml rose syrup.", "For the next drink add 2 g cinnamon."] {
                let cue = SocialEvidence(kind: kind, position: 2, text: text)
                let ticket = read([cue, cue])
                let draft = try #require(ticket.findings.recipes.first)
                #expect(draft.isCompleteForSocialSave || ticket.draftForConfirmation != nil || ticket.captionForConfirmation != nil)
            }
        }
        let split = read([.init(kind: .frame, position: 3, text: "Add 8 ml"),
                          .init(kind: .frame, position: 5, text: "of honey.")])
        let drink = try #require(split.findings.recipes.first)
        #expect(drink.drink.items.map(\.amount) == [60, 120, 15])
        #expect(!drink.isCompleteForSocialSave && split.draftForConfirmation == nil && split.captionForConfirmation == nil)
    }

    @Test func anArticleAfterAFractionCannotTurnItIntoAWholePortion() throws {
        let source = "https://www.instagram.com/reel/ImaginedFractions/"
        let variants = [
            ("0.5", "1/2 of a"), ("0.25", "¼ a"), ("0.125", "an eighth of a"),
            ("1/3", "one third of a"), ("0.75", "three quarters of a"),
            ("2/3", "two thirds of a"), ("0.25", "a quarter of one"),
            ("1.75", "one and three quarters of a"), ("1.5", "one ½"),
            ("0.25", "one fourth"), ("0.75", "three quarters"), ("0.25", "quarter"),
            ("1.5", "one and a half of a"), ("1/3", "a third"), ("1.75", "one and three quarters"),
            ("1.5", "one and one-half"), ("1.5", "one and half")
        ]
        for (printed, spoken) in variants {
            let line = "Then I add \(spoken) teaspoon of maple syrup."
            let input = SocialEvidence(kind: .speech, position: 3, text: line)
            for agrees in [true, false] {
                let dose = agrees ? printed : "2"
                let caption = "Birch Latte\n52 ml espresso\n130 ml almond milk\n\(dose) tsp maple syrup\nWhisk over ice."
                // Speech adds a general review notice even for an exact
                // repeat. Compare against the same dose spoken directly.
                let exact = SocialEvidence(kind: .speech, position: 3, text: "Then I add \(dose) tsp maple syrup.")
                let original = SocialReader.read(source: source, caption: caption, supplemental: [exact])
                let checked = SocialReader.read(source: source, caption: caption, supplemental: [input])
                let draft = try #require(checked.recipes.first)
                let previous = try #require(original.recipes.first)
                #expect(draft.drink.items.map(\.amount) == previous.drink.items.map(\.amount))
                let ticket = SocialTicket(owner: "guest", source: source, findings: checked)
                if agrees {
                    #expect(draft.warnings == previous.warnings, "\(spoken)")
                    #expect(draft.isCompleteForSocialSave || ticket.draftForConfirmation != nil ||
                            ticket.captionForConfirmation != nil, "\(spoken)")
                } else {
                    #expect(!draft.isCompleteForSocialSave && ticket.draftForConfirmation == nil &&
                            ticket.captionForConfirmation == nil, "\(spoken)")
                }
            }
        }
    }

    @Test func aRepeatedSpokenFractionStillMeansOneListedDose() throws {
        let source = "https://www.instagram.com/reel/ImaginedFraction/"
        let caption = "Pinecone Latte\n52 ml brewed coffee\n115 ml almond milk\n1.5 tsp honey\nShake over ice."
        for text in ["I like to add 1 and 1/2 tsp honey.", "I like to add one and a half teaspoons of honey.",
                     "I like to add 1½ tsp honey.", "Some people add 1 tbsp chocolate syrup."] {
            let input = SocialEvidence(kind: .speech, position: 1, text: text)
            let result = SocialReader.read(source: source, caption: caption, supplemental: [input])
            let ticket = SocialTicket(owner: "guest", source: source, findings: result)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [52, 115, 1.5])
            #expect(draft.isCompleteForSocialSave || ticket.draftForConfirmation != nil || ticket.captionForConfirmation != nil)
        }
    }

    @Test func aTimedDirectionCannotHideOneMeasuredAddition() throws {
        let source = "https://www.instagram.com/reel/ImaginedDirections/"
        let lines = ["Add 55 ml espresso.", "Pour in 150 ml oat milk.",
                     "Shake for 20 seconds then add 1 tsp ginger juice.", "Stir over ice."]
        let cues = lines.enumerated().map { SocialEvidence(kind: .speech, position: 2 + 3 * $0.offset, text: $0.element) }
        let post = SocialPostEvidence(caption: "Sage Coffee", media: [], cues: cues)
        let result = SocialReader.read(source: source, caption: "Sage Coffee", supplemental: post.blocks)
        var ticket = SocialTicket(owner: "guest", source: source, findings: result)
        let draft = try #require(ticket.findings.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [55, 150])
        #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        ticket.confirm(.whenReady)
        #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
    }

    @Test func oneSpokenRecipeBesideMatchingAndIncidentalText() throws {
        let note = "Tea for our afternoon break"
        let name = "Honeydew Mint Iced Tea"
        for intro in [name, "Make \(name) with me.", "Today we're making a \(name)."] {
            let lines = [intro, "Use 170 ml jasmine tea.", "Add 20 ml mint syrup and 1 tsp honey.",
                         "Add 2 oz honeydew juice.", "Shake over ice."]
            let audio = lines.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 3, text: $0.element)
            }
            for overlay in [name, "Sunday at home", "20 ml mint syrup", "Shake over ice.",
                            name + "\n170 ml jasmine tea\n20 ml mint syrup"] {
                let frames = [SocialEvidence(kind: .frame, position: 1, text: overlay)]
                for timed in [true, false] {
                    let post = SocialPostEvidence(caption: note, media: frames + (timed ? [] : audio), cues: timed ? audio : [])
                    let result = SocialReader.read(source: short, caption: note, supplemental: post.blocks)
                    let draft = try #require(result.recipes.first)
                    #expect(result.recipes.count == 1 && draft.drink.name == name)
                    #expect(draft.drink.items.map(\.name) == ["jasmine tea", "mint syrup", "honey", "honeydew juice"])
                    #expect(draft.drink.items.map(\.amount) == [170, 20, 1, 2])
                    var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                    ticket.confirm(.whenReady)
                    #expect(ticket.readyIDs(automatic: true).isEmpty)
                }
            }
        }
    }

    @Test func aCompleteNarrationCannotCancelAnotherSource() {
        let note = "A tea after dinner"
        let lines = ["Citrus Orchard Tea", "Use 200 ml green tea.", "Stir in 1 tbsp jam.",
                     "Add 15 ml orange juice.", "Serve over ice."]
        let cues = lines.enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset * 3, text: $0.element)
        }
        for text in ["No jam", "Corrections: 2 tbsp jam", "Never use orange juice!",
                     "Optional: add 1 tsp saffron.", "1/ tsp ginger", "Lemongrass Chai", "Not for human consumption."] {
            let frames = [SocialEvidence(kind: .frame, position: 1, text: text)]
            let post = SocialPostEvidence(caption: note, media: frames, cues: cues)
            let result = SocialReader.read(source: short, caption: note, supplemental: post.blocks)
            if text.hasPrefix("Not for") { #expect(result.recipes.isEmpty) }
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aSpokenInvitationDoesNotBecomePartOfTheName() throws {
        for note in ["A quiet morning before work", "I love my tea", "My afternoon break"] {
            let speech = ["Make Chrysanthemum Iced Tea with me.", "Pour in 140 ml green tea.",
                          "Add 1 tsp honey and 30 ml lemon juice.", "Stir and pour over ice."]
            let audio = speech.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 2, text: $0.element, channel: .spoken)
            }
            let read = SocialReader.read(source: short, caption: note, supplemental: audio)
            let draft = try #require(read.recipes.first)
            #expect(draft.drink.name == "Chrysanthemum Iced Tea")
            #expect(draft.drink.items.compactMap(\.amount) == [140, 1, 30])
        }
    }

    @Test func anAdditionalGarnishOnTheSameListNeedsReview() throws {
        let rows = ["Orange Mocha", "3 oz coffee", "2 tsp cocoa", "1 tsp orange syrup",
                    "A drizzle of orange syrup", "Mix and serve."]
        let text = rows.joined(separator: "\n")
        let results = [
            SocialReader.read(source: short, caption: text),
            SocialReader.read(source: short, caption: rows[0], supplemental: [
                .init(kind: .frame, position: 1, text: text)
            ]),
            read(rows[0], slides: [text])
        ]
        for result in results {
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.compactMap(\.amount) == [3, 2, 1])
            #expect(recipe.drink.items.contains { $0.name == "orange syrup" && $0.unit == "drizzle" })
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func servingOrderDoesNotAddASecondUnmeasuredIngredient() throws {
        for verb in ["Layer", "Assemble"] {
            let directions = ["Steep 2 bags tea in 100 ml water.", "Mix 1 tsp cinnamon and 1 tbsp honey.",
                              "\(verb) tea, 2 oz milk, syrup.", "Shake over ice."]
            let frames = directions.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset, text: $0.element) }
            let reading = SocialReader.read(source: short, caption: "Spiced Milk Tea", supplemental: frames)
            let recipe = try #require(reading.recipes.first)
            #expect(recipe.drink.items.contains { $0.name == "milk" && $0.amount == 2 })
            #expect(!recipe.drink.items.contains { $0.name == "syrup" })
        }
    }

    @Test func aSoftMeasureInAReactionCannotBeConfirmedAsFood() throws {
        for phrase in ["A dash of courage is all it takes.", "A handful of smiles from us.",
                       "A splash of summer on the way.", "A pinch of joy."] {
            let text = "Juniper Tea\n1 cup black tea\n20 ml lemon juice\n\(phrase)\nShake with ice."
            for result in [SocialReader.read(source: short, caption: text),
                           SocialReader.read(source: short, caption: "Juniper Tea", supplemental: [
                            .init(kind: .frame, position: 0, text: text)
                           ])] {
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.compactMap(\.amount) == [1, 20])
                if draft.drink.items.count > 2 {
                    var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                    #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                    ticket.confirm(.whenReady)
                    #expect(ticket.readyIDs(automatic: true).isEmpty)
                }
                #expect(!draft.drink.items.contains { $0.name.split(separator: " ").count > 3 })
            }
        }
    }

    @Test func unnumberedKitchenPortionsStayWithTheirList() throws {
        for item in ["a pinch of sea salt", "a splash of almond milk", "a drizzle of honey", "a dash of saffron"] {
            let text = "Apricot Tea\n125 ml jasmine tea\n1 tsp apricot syrup\n\(item)\nStir well."
            let name = String(item.split(separator: " ").dropFirst(3).joined(separator: " "))
            let caption = SocialReader.read(source: short, caption: text)
            let photo = read("Apricot Tea", slides: [text])
            for result in [caption, photo] {
                let draft = try #require(result.recipes.first)
                let ingredient = try #require(draft.drink.items.first(where: { $0.name == name }))
                #expect(ingredient.amount == nil && ingredient.unit.contains(item.split(separator: " ")[1]))
            }
        }
    }

    @Test func spokenRecipeWithASpecificTitleCanOutweighAnIntroductoryCaption() throws {
        for channel in [SocialEvidence.Channel.timed, .spoken] {
            let steps = ["Today we're making a Quince Iced Tea.", "Start with 200 ml green tea.",
                         "Add 1 tsp honey and 18 ml quince syrup.", "Shake with ice."]
            let words = steps.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 3, text: $0.element, channel: channel)
            }
            for caption in ["Tea on the terrace", "An iced tea before lunch.", "My tea after a long walk"] {
                let result = SocialReader.read(source: short, caption: caption, supplemental: words)
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.name.placeWords == "quince iced tea")
                #expect(draft.drink.items.map(\.name) == ["green tea", "honey", "quince syrup"])
                #expect(draft.drink.items.map(\.amount) == [200, 1, 18])
                #expect(draft.drink.steps.count == 3)
                var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
            for caption in ["Quince Chai", "Don't add honey to my tea", "Tea for 4", "Tea recipe\nNo sugar"] {
                let result = SocialReader.read(source: short, caption: caption, supplemental: words)
                var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    private let source = "https://www.tiktok.com/@bakery/photo/910"
    private let short = "https://www.tiktok.com/t/FromAShare"

    private func read(_ title: String, slides: [String]) -> SocialFindings {
        let images = slides.enumerated().map {
            SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element)
        }
        return SocialReader.read(source: source, caption: title, supplemental: images)
    }

    @Test func separateCoverAndServingCardsSurviveAFollowingPreparation() throws {
        for heading in ["Glass recipe", "For the drink:", "Ingredients:"] {
            let result = read("Notes from class", slides: [
                "Blood orange cold brew", "\(heading)\n140 ml cold brew\n22 ml orange juice",
                "Anise foam\n50 ml cream\n11 g sugar\n2 g anise",
                "Whisk until fluffy.\nTop the coffee."
            ])
            let glass = try #require(result.recipes.first { !$0.asComponent })
            let preparation = try #require(result.recipes.first { $0.asComponent })
            #expect(result.recipes.count == 2)
            #expect(glass.drink.name.placeWords == "blood orange cold brew")
            #expect(glass.drink.items.map(\.quantity) == ["140 ml", "22 ml"])
            #expect(glass.drink.steps.isEmpty)
            #expect(preparation.drink.name.placeWords == "anise foam")
            #expect(preparation.drink.items.map(\.quantity) == ["50 ml", "11 g", "2 g"])
            #expect(preparation.drink.steps == ["Whisk until fluffy.", "Top the coffee."])
            #expect(result.recipes.allSatisfy { $0.components.isEmpty && !$0.isCompleteForSocialSave })
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func anExplicitFoamRowOnAServingKeepsItsOwnDose() throws {
        let heading = "Clove mocha"
        let base = "For each drink:\n1 shot espresso\n140 ml cocoa"
        let foam = "Clove foam\n80 ml cream\n5 g cloves\nWhisk until fluffy."
        let noDose = read("", slides: [heading, base + "\nClove foam\nMix over ice.", foam])
        let glass = try #require(noDose.recipes.first { !$0.asComponent })
        #expect(glass.drink.items.map(\.name) == ["espresso", "cocoa", "Clove foam"])
        #expect(glass.drink.items.map(\.amount) == [1, 140, nil])
        #expect(glass.drink.steps == ["Mix over ice."])
        #expect(glass.components.isEmpty && noDose.recipes.count == 2)
        #expect(SocialTicket(owner: "guest", source: source, findings: noDose).draftForConfirmation == nil)

        let measured = read("", slides: [heading, base + "\n14 ml clove foam\nMix over ice.", foam])
        let linked = try #require(measured.recipes.first)
        #expect(measured.recipes.count == 1 && linked.selected.count == 1)
        #expect(linked.drink.items.last?.amount == 14 && linked.drink.items.last?.componentID == linked.selected.first?.id)
    }

    @Test func aSplitServingNeverClaimsAnotherTitleOrJumpsAMissingPage() {
        let body = "For one cup:\n2 shots espresso\n120 ml oat milk"
        let topping = "Pine syrup\n60 ml water\n35 g sugar\nSimmer gently."
        for pair in [["Citrus latte", "", body], ["Citrus latte", "Intermission", body],
                     ["Try our latte", body], ["Espresso grinder", body], ["Mocha at the diner", body],
                     ["Citrus latte", "Workshop notes\n" + body],
                     ["Citrus latte", "Apricot mocha\n" + body]] {
            let result = read("", slides: pair + [topping])
            #expect(result.recipes.allSatisfy { $0.asComponent || $0.drink.name.placeWords == "apricot mocha" })
            #expect(result.recipes.contains { $0.asComponent && $0.drink.name.placeWords == "pine syrup" })
        }
    }

    @Test func aCloseSequenceOfCardsCanShowTwoSeparateRecipesOnVideo() throws {
        let source = "https://www.instagram.com/reel/StudioClass/"
        let frames = [
            SocialEvidence(kind: .frame, position: 1, text: "Winter matcha"),
            SocialEvidence(kind: .frame, position: 3, text: "For one mug:\n4 g matcha\n100 ml soy milk"),
            SocialEvidence(kind: .frame, position: 5, text: "Rose foam\n60 ml cream\n10 ml rose water\nFroth until smooth.")
        ]
        for caption in ["", "Winter matcha"] {
            let found = SocialReader.read(source: source, caption: caption, supplemental: frames)
            let serving = try #require(found.recipes.first { !$0.asComponent })
            let foam = try #require(found.recipes.first { $0.asComponent })
            #expect(found.recipes.count == 2)
            #expect(serving.drink.name.placeWords == "winter matcha" && serving.drink.steps.isEmpty)
            #expect(serving.drink.items.map(\.amount) == [4, 100])
            #expect(foam.drink.items.map(\.amount) == [60, 10] && foam.drink.steps == ["Froth until smooth."])
            #expect(found.recipes.allSatisfy { $0.components.isEmpty && !$0.isCompleteForSocialSave })
            var ticket = SocialTicket(owner: "guest", source: source, findings: found)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
        let duplicate = SocialEvidence(kind: .frame, position: 2, text: frames[0].text)
        let far = SocialEvidence(kind: .frame, position: 25, text: frames[2].text)
        let other = SocialEvidence(kind: .frame, position: 3, text: "Rose tea\n1 tsp tea\n170 ml water")
        let words = SocialEvidence(kind: .speech, position: 3, text: frames[1].text)
        #expect(SocialPhotoRecipes.separateVideoCards("", frames: [frames[0], duplicate, frames[1], frames[2]])?.count == 2)
        for invalid in [[frames[0], frames[1], far], [frames[0], other, frames[2]], [frames[0], words, frames[2]]] {
            #expect(SocialPhotoRecipes.separateVideoCards("", frames: invalid) == nil)
        }
        let written = "Oat latte\n110 ml oat milk\n1 shot espresso\nShake with ice."
        let result = SocialReader.read(source: source, caption: written, supplemental: frames)
        #expect(result.recipes.first?.drink.name.placeWords == "oat latte")
        #expect(result.recipes.first?.drink.items.map(\.amount) == [110, 1])
    }

    @Test func aSharedSlideshowCanReachThePhoneReader() throws {
        let link = try #require(SocialPostLink(source))
        #expect(SocialPublicPost.supports(link))
        #expect(try SocialPublicPost.destination(source + "?track=1", for: #require(SocialPostLink(short))) == link)
        #expect(!SocialPublicPost.supports(try #require(SocialPostLink("https://www.instagram.com/p/still"))))
    }

    @Test func photoCardsCanContinueOnTheNextSlideWithoutMixingFlavors() throws {
        let result = read("Two syrup recipes for coffee", slides: [
            "OUR FALL\nSYRUP RECIPES",
            "PACKING CO.\n7 oz. (196 g)\nspiced pear\n-1 c sugar\n- 1 c. water\n- 1/4 tsp cinnamon™\nBring to boil and simmer for 8 min",
            "coconut vanilla\n- 1 c. sugar\n-1/2 cup water\n- 2 tsp coconut extract",
            "Combine sugar and water.\nSimmer for 6 minutes.\nTurn off heat and add extract.",
            "FOLLOW FOR MORE"
        ])
        #expect(result.recipes.map(\.drink.name) == ["Spiced Pear Syrup", "Coconut Vanilla Syrup"])
        let first = try #require(result.recipes.first)
        #expect(first.drink.items.map(\.name) == ["sugar", "water", "cinnamon"])
        #expect(first.drink.items.map(\.unit) == ["cup", "cup", "tsp"])
        #expect(first.drink.items.last?.amount == 0.25)
        #expect(first.drink.steps.count == 1)
        #expect(result.recipes.last?.drink.steps.count == 3)
        #expect(result.recipes.allSatisfy { $0.asComponent && $0.source == source && !$0.isCompleteForSocialSave })
        #expect(SocialTicket(owner: "guest", source: source, findings: result).selectedIDs.isEmpty)
        var choices = SocialTicket(owner: "guest", source: source, findings: result)
        choices.reviewed.insert(first.id)
        choices.confirm(.selection)
        #expect(choices.readyIDs(automatic: false) == [first.id])
        choices.complete(first.id, record: UUID())
        #expect(choices.findings.recipes.count == 1 && choices.pendingIDs.count == 1 && choices.valid)
        #expect(choices.readyIDs(automatic: true).isEmpty && !choices.isFinished)
    }

    @Test func aListIntroductionCannotNameTheDrinkOrJoinTheFirstMeasure() throws {
        let title = "Wild Honeysuckle Tea"
        let doses = ["5 ml rose water", "15 ml honey", "140 ml black tea"]
        let method = "Stir gently over ice."
        for intro in ["What I used", "Here's what you need:", "Drink ingredients:"] {
            let rows = [title, "Ingredients:", intro] + doses + [method]
            let card = rows.joined(separator: "\n")
            let cues = rows.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset, text: $0.element)
            }
            let post = SocialPostEvidence(caption: "", media: [], cues: cues)
            for result in [read("", slides: [card]), SocialReader.read(source: short, caption: card),
                           SocialReader.read(source: short, caption: "", supplemental: post.blocks)] {
                let drink = try #require(result.recipes.first?.drink, "\(intro)")
                #expect(drink.name == title)
                #expect(drink.items.map(\.name) == ["rose water", "honey", "black tea"])
                #expect(drink.items.map(\.amount) == [5, 15, 140])
                #expect(drink.steps == [method])
            }
        }
    }

    @Test func aMeasuredCardCanOpenWithAnInvitationWhilePreservingTheRecipe() throws {
        let name = "Maple Hill Mocha"
        let body = "\n20 ml maple syrup\n125 ml milk\n60 ml espresso\nPour over ice."
        for heading in ["Try my \(name)", "Make this \(name)", "You need to try this \(name)"] {
            let text = heading + body
            for result in [read("", slides: [text]), SocialReader.read(source: short, caption: text)] {
                let drink = try #require(result.recipes.first?.drink)
                #expect(drink.name == name)
                #expect(drink.items.map(\.amount) == [20, 125, 60])
                #expect(drink.steps == ["Pour over ice."])
            }
        }
        for heading in ["Enjoy Life Mocha", "Meet Cute Mocha", "Make Believe Mocha"] {
            let original = try #require(read("", slides: [heading + body]).recipes.first)
            #expect(original.drink.name == heading)
        }
    }


    @Test func afterAListOpenerKeepASplitDoseWithItsNoun() throws {
        let words = ["Winter Glow Coffee", "Here’s what we use", "20 ml", "almond milk",
                     "130 ml coffee", "2 g ground nutmeg", "Whisk until smooth."]
        let speech = words.enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset * 2, text: $0.element)
        }
        let post = SocialPostEvidence(caption: "", media: speech, cues: [])
        let result = SocialReader.read(source: short, caption: "", supplemental: post.blocks)
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.name == "Winter Glow Coffee")
        #expect(drink.items.map(\.name) == ["almond milk", "coffee", "ground nutmeg"])
        #expect(drink.items.map(\.amount) == [20, 130, 2])
        #expect(drink.steps == ["Whisk until smooth."])
    }

    @Test func aNounPhraseOrSectionLabelNeedsReview() throws {
        let name = "River Breeze Coffee"
        let portion = "\n135 ml iced coffee\n20 ml cream\n"
        let action = "Blend for 15 seconds."
        for card in [name + portion + action + "\nBlend of flavors",
                     name + "\nFor the coffee" + portion + action] {
            let found = read("", slides: [card])
            #expect(found.recipes.count == 1)
            var ticket = SocialTicket(owner: "guest", source: source, findings: found)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        let plain = read("", slides: [name + portion + action])
        #expect(plain.recipes.first?.drink.steps == [action])
        #expect(SocialTicket(owner: "guest", source: source, findings: plain).draftForConfirmation != nil)
    }

    @Test func collectionLabelsKeepSharedIngredientDosesLocal() throws {
        let kinds = ["Pink Clover", "Basil Mist", "Red Quince", "Maple Bark"]
        let amounts = [41, 56, 86, 111]
        let cards = kinds.indices.map { i in
            "\(kinds[i])\n\(amounts[i]) ml water\n\(15 + i * 8) g sugar\nStir until clear."
        }
        let cover = "Syrups for morning drinks"
        for finding in [read(cover, slides: cards), read("", slides: [cover] + cards),
                        read(cover, slides: [cards[0] + "\n" + cards[1], cards[2], cards[3]])] {
            #expect(finding.recipes.map(\.drink.name) == kinds.map { $0 + " Syrup" })
            #expect(finding.recipes.map(\.drink.items.first?.amount) == amounts.map { Double($0) })
            #expect(!finding.recipes.flatMap(\.warnings).contains { $0.contains("post mentions") })
        }
    }

    @Test func aChangeOnlyChallengesTheRecipeItIdentifies() throws {
        let names = ["Morning Star", "Southern Winds", "Sugar Leaf", "Autumn Moon"]
        let cards = names.enumerated().map { i, name in
            "\(name)\n\(30 + i * 15) ml water\n12 g cane sugar\nStir until smooth."
        }
        let cover = "Sauces for a rainy day"
        let changed = "Correction: use 42 ml water."
        var edited = cards
        edited[2] += "\n" + changed
        for finding in [read(cover, slides: edited),
                        read(cover, slides: cards + [names[2] + "\n" + changed]),
                        read(cover, slides: cards + [cards[2].replacingOccurrences(of: "60 ml", with: "42 ml")]),
                        read(cover + "\nCorrection: use 42 ml water for Sugar Leaf Sauce.", slides: cards)] {
            try #require(finding.recipes.count == 4)
            let flags = finding.recipes.map { $0.warnings.joined(separator: " ") }
            #expect(flags.map { $0.contains("42 ml") } == [false, false, true, false])
            #expect(flags[2].contains("60 ml"))
        }
        let anonymous = read(cover, slides: cards + [changed])
        #expect(anonymous.recipes.count == names.count)
        #expect(anonymous.recipes.allSatisfy { $0.warnings.joined().contains("42 ml") })
    }

    @Test func aNamedCorrectionCanReferToADifferentCard() throws {
        let labels = ["A Winter Dawn", "One Morning", "Honey & Sun", "Green Flame"]
        let cover = "Syrups for weekend drinks"
        let cards = labels.enumerated().map { i, label in
            "\(label)\n\(61 + i * 12) ml water\n9 g cane sugar\nStir gently."
        }
        let changed = "Correction: use 56 ml water."
        var edited = cards
        edited[1] += "\n" + changed
        edited[3] += "\n" + changed
        let tags = read(cover, slides: edited)
        #expect(tags.recipes.map { $0.warnings.joined().contains("56 ml") } == [false, true, false, true])
        edited = cards
        edited[3] += "\nCorrection: use 56 ml water for A Winter Dawn Syrup."
        let directed = read(cover, slides: edited)
        #expect(directed.recipes.map { $0.warnings.joined().contains("56 ml") } == [true, false, false, false])
        let caption = read(cover + "\nCorrection: use 56 ml water for Honey & Sun.", slides: cards)
        #expect(caption.recipes.map { $0.warnings.joined().contains("56 ml") } == [false, false, true, false])
        edited = cards
        edited[3] += "\nCorrection: for One Morning, use 56 ml water."
        let prefixed = read(cover, slides: edited)
        #expect(prefixed.recipes.map { $0.warnings.joined().contains("56 ml") } == [false, true, false, false])
        edited = cards
        edited[0] = edited[0].replacingOccurrences(of: labels[0], with: "Ground Cinnamon")
        edited[2] += "\nCorrection: use 56 ml water and ground cinnamon."
        let extra = read(cover, slides: edited)
        #expect(extra.recipes.map { $0.warnings.joined().contains("56 ml") } == [false, false, true, false])
    }

    @Test func aCorrectionCanNameDifferentServingsOnEitherSideOfEachDose() throws {
        let names = ["Blue Fern", "Blue Fern Gold", "Hazel & Fig", "Scarlet Bark"]
        let amounts = [71, 83, 97, 109]
        let cards = names.indices.map { "\(names[$0])\n\(amounts[$0]) ml water\n11 g sugar\nStir until smooth." }
        let cover = "Syrups for winter drinks"
        for note in ["Correction: for Blue Fern Gold, use 42 ml water and 68 ml water for Hazel & Fig.",
                     "Correction: use 42 ml water for Blue Fern Gold. Use 68 ml water for Hazel & Fig.",
                     "Correction: Blue Fern Gold, use 42 ml water. Hazel & Fig, use 68 ml water.",
                     "Correction: use 68 ml water in Hazel & Fig Syrup; for Blue Fern Gold Syrup, use 42 ml water."] {
            var edited = cards
            edited[3] += "\n" + note
            for result in [read(cover + "\n" + note, slides: cards), read(cover, slides: edited)] {
                let warnings = result.recipes.map { $0.warnings.joined(separator: " ") }
                #expect(warnings.map { $0.contains("42 ml") } == [false, true, false, false], "\(note)")
                #expect(warnings.map { $0.contains("68 ml") } == [false, false, true, false], "\(note)")
                #expect(result.recipes.map { $0.drink.items.first?.amount } == amounts.map { Double($0) })
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
        // A later correction has its own dose. It cannot divide the
        // preceding list of cards that share a single measurement.
        for ending in [". Use 68 ml water for Scarlet Bark.", "; for Scarlet Bark, use 68 ml water."] {
            let note = "Correction: use 42 ml water for Blue Fern Gold and Hazel & Fig" + ending
            for result in [read(cover + "\n" + note, slides: cards), read(cover, slides: cards + [note])] {
                let warnings = result.recipes.map { $0.warnings.joined(separator: " ") }
                #expect(warnings.map { $0.contains("42 ml") } == [false, true, true, false])
                #expect(warnings.map { $0.contains("68 ml") } == [false, false, false, true])
            }
        }
    }

    @Test func sharedFlavorWordsAndAmbiguousDosePairsNeverAssignAnotherCardDose() throws {
        let names = ["Pink Willow", "Pink Willow Mist", "Honey Orchard", "Ground Cinnamon"]
        let cards = names.indices.map { "\(names[$0])\n\(60 + 10 * $0) ml water\n8 g sugar\nStir until clear." }
        let cover = "Sauces for cold drinks"
        let original = read(cover, slides: cards)
        try #require(original.recipes.count == 4)
        for (note, expected) in [
            ("Correction: for Pink Willow Mist, use 37 ml water.", [false, true, false, false]),
            ("Correction: use 37 ml water for Pink Willow Mist only.", [false, true, false, false]),
            ("Correction: for the Pink Willow Sauce ONLY, use 37 ml water.", [true, false, false, false]),
            ("Correction: use 37 ml water for Pink Willow Mist and Honey Orchard only.", [false, true, true, false]),
            ("Correction: use 37 ml water for Pink Willow Mist Reserve Sauce only.", [false, false, false, false]),
            ("Correction: use 37 ml water for Pink Willow Only Reserve Sauce.", [false, false, false, false]),
            ("Correction: use 37 ml water for Violet Pine Sauce only.", [false, false, false, false]),
            ("Correction: use 37 ml water for Pink Willow Mist and Honey Orchard.", [false, true, true, false]),
            ("Correction: for Honey Orchard, use 37 ml water and ground cinnamon.", [false, false, true, false]),
            ("Correction: use 37 ml water for Pink Willow Reserve Sauce.", [false, false, false, false]),
            ("Correction: use 37 ml water for Violet Pine Sauce.", [false, false, false, false])
        ] {
            var edited = cards
            edited[3] += "\n" + note
            for result in [read(cover + "\n" + note, slides: cards), read(cover, slides: edited)] {
                #expect(result.recipes.map { $0.warnings.joined().contains("37 ml") } == expected, "\(note)")
                #expect(result.recipes.map { $0.drink.items.map(\.quantity) } == original.recipes.map { $0.drink.items.map(\.quantity) })
            }
        }
        // A number happens to equal an existing dose. That cannot prove
        // which of the two cards either number corrected.
        let note = "Correction: use 70 ml and 43 ml water for Pink Willow Mist and Honey Orchard."
        let unnamed = "Correction: use 70 ml for Pink Willow Mist and 43 ml for Honey Orchard."
        let unclear = "Correction: use 43 ml water for Pink Willow Mist or Honey Orchard."
        for result in [read(cover + "\n" + note, slides: cards), read(cover, slides: cards + [note]),
                       read(cover + "\n" + unnamed, slides: cards), read(cover, slides: cards + [unclear])] {
            let warnings = result.recipes.map { $0.warnings.joined(separator: " ") }
            #expect(warnings.map { $0.contains("mentions a correction") } == [false, true, true, false])
            #expect(warnings.allSatisfy { !$0.contains("43 ml") && !$0.contains("70 ml") })
            #expect(result.recipes.map { $0.drink.items.map(\.quantity) } == original.recipes.map { $0.drink.items.map(\.quantity) })
            #expect(result.recipes.map { $0.drink.items.map(\.name) } == original.recipes.map { $0.drink.items.map(\.name) })
        }
    }

    @Test func aLabelBetweenTheNameAndTheListStaysWithItsOwnPhotoCard() throws {
        let names = ["Pine Bloom", "Fig Frost", "Mint Leaf", "Autumn Bark"]
        let yields = ["Makes one batch", "Serves: 3", "Yield: 120 ml", "4 servings"]
        let notes = ["A Kitchen Favorite", "My winter favourite", "Perfect for sharing", "OUR WEEKEND FAVORITE"]
        let cover = "Syrups for cold nights"
        let cards = names.indices.map { i in
            [names[i], notes[i], yields[i], "\(60 + i * 5) ml water", "\(12 + i) g sugar", "Stir for \(i + 1) minutes."].joined(separator: "\n")
        }
        for slides in [cards, [cards[0] + "\n" + cards[1], cards[2], cards[3]]] {
            let result = read(cover, slides: slides)
            #expect(result.recipes.map(\.drink.name) == names.map { $0 + " Syrup" })
            #expect(result.recipes.map(\.drink.yield) == yields)
            #expect(result.recipes.map { $0.drink.items.map(\.name) } == names.map { _ in ["water", "sugar"] })
            #expect(result.recipes.map { $0.drink.items.first?.amount } == [60, 65, 70, 75])
            #expect(result.recipes.map(\.drink.steps) == names.indices.map { ["Stir for \($0 + 1) minutes."] })
            #expect(!result.recipes.flatMap(\.warnings).contains { $0.contains("post mentions") })
        }
    }

    @Test func aYieldOrEndorsementCannotNameARecipe() throws {
        for note in ["Makes one batch", "A Kitchen Favorite", "This is my favorite.", "Perfect for sharing", "Yield: 75 ml"] {
            let card = note + "\n55 ml water\n20 g sugar\nWhisk gently."
            let result = read("Syrups for cold nights", slides: [card, card.replacingOccurrences(of: "55", with: "98")])
            #expect(result.recipes.isEmpty)
        }
    }

    @Test func aSubtitleNeedsATitleAndTwoIndependentMeasures() throws {
        let cover = "Syrups for weekdays"
        let control = "A rainy day\n35 ml water\n15 g sugar\nStir carefully."
        let soft = "New Dawn\nA house favorite\nMakes 3 cups\n45 ml water\n? tsp honey\nWhisk gently."
        let unsure = read(cover, slides: [control, soft])
        #expect(unsure.recipes.map(\.drink.name) == ["A Rainy Day Syrup"])
        let clear = soft.replacingOccurrences(of: "? tsp honey", with: "? tsp honey\n14 g sugar")
        let found = read(cover, slides: [control, clear])
        #expect(found.recipes.map(\.drink.name) == ["A Rainy Day Syrup", "New Dawn Syrup"])
        let second = try #require(found.recipes.last?.drink)
        #expect(second.yield == "Makes 3 cups")
        let honey = try #require(second.items.first { $0.name == "honey" })
        #expect(honey.amount == nil && honey.unit == "tsp")
    }

    @Test func repeatedHeadingsStillCompareWithinTheNamedRecipe() throws {
        let first = "A Winter Morning\nA house favorite\nMakes 3 mugs\n51 ml water\n23 g sugar\nStir well."
        let second = "Daylight Spice\nMakes 1 mug\nAn old favourite\n71 ml water\n23 g sugar\nStir well."
        let result = read("Sauces for coffee", slides: [first, second, first.replacingOccurrences(of: "51", with: "59")])
        #expect(result.recipes.map(\.drink.name) == ["A Winter Morning Sauce", "Daylight Spice Sauce"])
        #expect(result.recipes.map(\.drink.yield) == ["Makes 3 mugs", "Makes 1 mug"])
        #expect(result.recipes.map { $0.warnings.joined().contains("59 ml") } == [true, false])
    }

    @Test func singleIngredientSlidesRespectOrderAndOmittedAmounts() throws {
        let result = read("Hazelnut Cloud Latte", slides: [
            "If you add 2 tbsp of\nHazelnut Butter", "Tsp of sweetened\ncondensed milk",
            "Pinch of\nSea Salt", "Milk of choice", "Double Espresso\nblend",
            "JAR\nVanilla Cold\nFoam", "You get a Hazelnut\nCloud Latte"
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Hazelnut Cloud Latte" && !draft.asComponent)
        #expect(draft.drink.items.map { $0.name.lowercased() } ==
                ["hazelnut butter", "sweetened condensed milk", "sea salt", "milk of choice", "espresso", "vanilla cold foam"])
        #expect(draft.drink.items.map(\.amount) == [2, nil, nil, nil, 2, nil])
        #expect(draft.drink.steps.joined().localizedCaseInsensitiveContains("blend"))
        #expect(!draft.isCompleteForSocialSave)
        var shared = SocialTicket(owner: "guest", source: source, findings: result)
        shared.confirm(.whenReady)
        #expect(shared.readyIDs(automatic: true).isEmpty)
        let persisted = try JSONEncoder().encode(shared)
        var opened = try JSONDecoder().decode(SocialTicket.self, from: persisted)
        #expect(opened.draftForConfirmation?.id == draft.id)
        opened.confirmDraft(UUID())
        #expect(opened.selectedIDs.isEmpty)
        opened.confirmDraft(draft.id)
        #expect(opened.readyIDs(automatic: false) == [draft.id] && opened.valid)
        var partial = shared
        partial.findings.incomplete = true
        partial.confirmDraft(draft.id)
        #expect(partial.selectedIDs.isEmpty && partial.draftForConfirmation == nil)
        #expect(!String(decoding: persisted, as: UTF8.self).contains("If you add"))
    }

    @Test func aRunOnCaptionKeepsSeparateServingsAndPairedUnits() throws {
        let words = "Favorites 👇 Lemon Latte Recipe 🍋: - cover lemon peels with sugar - brew a double espresso - pour over ice & 4 oz/ 120 ml of oat milk Enjoy! 🍦 Salted Affogato 🍨 Simple recipe: - 2 scoops vanilla ice cream - add flaky salt - double shot of espresso 😍 Mango Coffee Recipe 🥭: - add to a blender: 150 ml/ 5 oz of oat milk, 1/2 mango, 1 tsp honey, 1/3 tsp cinnamon - blend until smooth - brew a double espresso - top it with mango cream #icedcoffee"
        let result = SocialReader.read(source: short, caption: words)
        #expect(result.recipes.map(\.drink.name) == ["Lemon Latte", "Salted Affogato", "Mango Coffee"])
        let last = try #require(result.recipes.last)
        let topping = try #require(last.selected.first)
        #expect(topping.name == "Mango Cream")
        #expect(last.drink.items.contains { $0.componentID == topping.id })
        #expect(topping.items.filter { $0.name == "oat milk" }.count == 1)
        #expect(topping.items.first { $0.name == "mango" }?.amount == 0.5)
        #expect(topping.items.first { $0.name == "cinnamon" }?.amount == 1.0 / 3)
        #expect(result.recipes.allSatisfy { $0.drink.hasMethod && !$0.isCompleteForSocialSave })
        #expect(result.recipes.allSatisfy { $0.multipleFromPost == true && $0.sourceText.isEmpty })
        #expect(result.recipes.first?.drink.items.first { $0.name == "oat milk" }?.amount == 4)
        #expect(result.recipes.first?.drink.steps.joined().contains("mango") == false)
        #expect(result.recipes.dropFirst().first?.drink.items.first?.name == "vanilla ice cream")
    }

    @Test func aSpokenBatchNeedsACorroboratingNameAndActualCookingEvidence() throws {
        let title = SocialEvidence(kind: .frame, position: 0, text: "raspberry brown sugar\nvanilla syrup")
        let voice = SocialEvidence(kind: .speech, position: 3, text: "Today we’re making raspberry brown sugar vanilla coffee syrup. I let this simmer for around 8 minutes. Now add a cup of sugar. I’m using brown sugar. Let it dissolve. Add a dash of vanilla. A little squeeze of garbled juice. Let this cool.")
        let result = SocialReader.read(source: short, caption: "#coffeeathome", supplemental: [title, voice])
        let draft = try #require(result.recipes.first)
        #expect(draft.asComponent && draft.drink.name == "Raspberry Brown Sugar Vanilla Syrup")
        #expect(draft.drink.items.first { $0.name == "brown sugar" }?.amount == 1)
        #expect(draft.drink.items.first { $0.name.hasPrefix("raspberr") }?.amount == nil)
        #expect(!draft.drink.items.contains { $0.name.contains("garbled") })
        #expect(draft.drink.steps.joined().contains("8 minutes") && !draft.isCompleteForSocialSave)
        #expect(SocialReader.read(source: short, caption: "#coffee", supplemental: [title]).recipes.isEmpty)
        let other = SocialEvidence(kind: .frame, position: 0, text: "mint and cocoa syrup")
        #expect(SocialReader.read(source: short, caption: "", supplemental: [other, voice]).recipes.isEmpty)
    }

    @Test func aMissingSlideCannotBorrowStepsOrForceAnAutomaticSave() throws {
        let rows: [SocialEvidence] = [
            .init(kind: .slide, position: 2, text: "honey ginger\n1 cup honey\n2 cups water"),
            .init(kind: .slide, position: 4, text: "Stir in cocoa.\nBoil 12 minutes.")
        ]
        let result = SocialReader.read(source: source, caption: "Syrup recipes", supplemental: rows)
        let item = try #require(result.recipes.first)
        #expect(item.drink.steps.isEmpty && item.drink.name == "Honey Ginger Syrup")
        #expect(!item.isCompleteForSocialSave && result.captionRecipe == nil)
        #expect(SocialTicket(owner: "guest", source: source, findings: result).draftForConfirmation == nil)
        #expect(SocialPhotoRecipes.read("Salt Latte", slides: rows.reversed()).isEmpty)
    }

    @Test func aTitledDrinkCanSpanIndependentCaptionSpeechAndRepeatedOverlays() throws {
        let heading = "Black Sesame Latte ☕️\nIngredients: 120ml oat milk\n#coffeetime"
        let media: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "FULL RECIPE IN THE CAPTION\nFollow for more coffee"),
            .init(kind: .frame, position: 2, text: "1½ tsp\nblack sesame paste"),
            .init(kind: .frame, position: 3, text: "1½ tsp black sesame paste\n120 ml OAT MILK"),
            .init(kind: .frame, position: 6, text: "Oat milk: 120 ml\nShop my kitchen"),
            .init(kind: .speech, position: 1, text: "Whisk the paste until smooth. Pull two shots of espresso."),
            .init(kind: .speech, position: 7, text: "Pour over ice. Follow for recipes.")
        ]
        for link in [short, "https://www.instagram.com/reel/Unrelated1"] {
            let result = SocialReader.read(source: link, caption: heading, supplemental: media)
            let draft = try #require(result.recipes.first)
            #expect(result.recipes.count == 1 && draft.drink.name == "Black Sesame Latte")
            #expect(draft.drink.items.count == 3)
            #expect(draft.drink.items.first { $0.name.ingredientKey == "black sesame paste" }?.quantity == "1.5 tsp")
            #expect(draft.drink.items.first { $0.name.ingredientKey == "oat milk" }?.quantity == "120 ml")
            #expect(draft.drink.items.first { $0.name.ingredientKey == "espresso" }?.quantity == "2 shots")
            #expect(draft.drink.steps == ["Whisk the paste until smooth.", "Pull two shots of espresso.", "Pour over ice."])
            #expect(draft.sourceText.isEmpty && !draft.isCompleteForSocialSave)
            var ticket = SocialTicket(owner: "guest", source: link, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aSpokenMethodCanSupplySeveralMeasuredIngredientsInOneSentence() throws {
        let words = "Let's make a cardamom chai. Combine one and a half teaspoons of tea with 180 ml water. " +
            "Steep for 4 minutes. Add half a cup of milk and ¼ tsp cardamom. Strain into a cup."
        let result = SocialReader.read(source: short, caption: "Save for later!", supplemental: [
            .init(kind: .speech, position: 0, text: words)
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name.ingredientKey == "cardamom chai")
        #expect(draft.drink.items.map(\.name) == ["tea", "water", "milk", "cardamom"])
        #expect(draft.drink.items.map(\.amount) == [1.5, 180, 0.5, 0.25])
        #expect(draft.drink.steps.count == 4 && draft.drink.steps[1] == "Steep for 4 minutes.")
        #expect(draft.warnings.count == 1 && !draft.isCompleteForSocialSave)
    }

    @Test func printedMeasuresWinConflictsWithoutTurningAReviewIntoAnAutomaticSave() throws {
        let result = SocialReader.read(source: short, caption: "Chestnut Mocha\n15 ml chestnut syrup\n100 ml milk", supplemental: [
            .init(kind: .frame, position: 1, text: "15ml chestnut syrup\n100 ml milk"),
            .init(kind: .speech, position: 2, text: "Add 30 milliliters of chestnut syrup. Blend until frothy.")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.quantity) == ["15 ml", "100 ml"])
        #expect(draft.warnings.contains { $0.contains("chestnut syrup") && $0.contains("30") })
        let ticket = SocialTicket(owner: "guest", source: short, findings: result)
        #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil && ticket.selectedIDs.isEmpty)
    }

    @Test func aFlattenedSpanishCaptionCanSupplyMethodAndFractionalDoses() throws {
        let result = SocialReader.read(source: short, caption:
            "Receta: Matcha helado. Ingredientes: 2,5 g de matcha + 60 ml de agua + 125 ml de leche. " +
            "Preparación: Mezcla el matcha con el agua. Añade la leche. #verano")
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name.ingredientKey == "matcha helado")
        #expect(draft.drink.items.map(\.name) == ["matcha", "agua", "leche"])
        #expect(draft.drink.items.map(\.amount) == [2.5, 60, 125])
        #expect(draft.drink.steps == ["Mezcla el matcha con el agua.", "Añade la leche."])
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func independentRecipeCardsCanSpanContiguousPhotosWithoutBorrowing() throws {
        let result = read("Two ideas for summer", slides: [
            "Pineapple Cold Brew\nIngredients:\n150 ml cold brew\n30 ml pineapple juice",
            "Method:\nShake with ice.\nPour into a glass.",
            "Jasmine Tea\nIngredients:\n2 g tea leaves\n180 ml water",
            "Steep for 3 minutes.\nStrain."
        ])
        #expect(result.recipes.map(\.drink.name) == ["Pineapple Cold Brew", "Jasmine Tea"])
        #expect(result.recipes.map { $0.drink.items.map(\.name) } == [["cold brew", "pineapple juice"], ["tea leaves", "water"]])
        #expect(result.recipes.map { $0.drink.steps } == [["Shake with ice.", "Pour into a glass."], ["Steep for 3 minutes.", "Strain."]])
        #expect(result.recipes.allSatisfy { $0.multipleFromPost == true && !$0.isCompleteForSocialSave })
    }

    @Test func preserveUnmeasuredRowsAndDoNotInventValuesForRanges() throws {
        let description = "Yuzu Coffee recipe 🍊 A bright morning! Ingredients: 1 shot espresso, " +
            "100 ml water, 10–20 ml yuzu juice, .25 tsp ginger\nIce\nA pinch of salt\nShake and pour over ice.\nSave this for later."
        let result = SocialReader.read(source: short, caption: description)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name == "Yuzu Coffee")
        #expect(recipe.drink.items.map { $0.name.lowercased() } == ["espresso", "water", "yuzu juice", "ginger", "ice", "salt"])
        #expect(recipe.drink.items.map(\.amount) == [1, 100, nil, 0.25, nil, nil])
        #expect(recipe.drink.items.first { $0.name == "yuzu juice" }?.quantity == "10–20 ml")
        #expect(recipe.drink.steps == ["Shake and pour over ice."] && !recipe.isCompleteForSocialSave)
    }

    @Test func equivalentActionsDoNotRepeatAcrossSpeechAndFrames() throws {
        let media: [SocialEvidence] = [
            .init(kind: .frame, position: 5, text: "Add 1 tbsp apricot jam.\n150 ml almond milk"),
            .init(kind: .speech, position: 6, text: "Then add one tablespoon of apricot jam. Shake well."),
            .init(kind: .speech, position: 3, text: "shots of espresso."),
            .init(kind: .speech, position: 2, text: "Pull two"),
            .init(kind: .frame, position: 9, text: "Shake well.")
        ]
        let draft = try #require(SocialReader.read(source: short, caption: "Apricot Latte", supplemental: media).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["espresso", "apricot jam", "almond milk"])
        #expect(draft.drink.steps == ["Pull two shots of espresso.", "Add 1 tbsp apricot jam.", "Shake well."])
        #expect(draft.warnings.count == 1)
    }

    @Test func onlyCorroboratedAmountsCanCrossAContiguousSlideSequence() throws {
        let result = read("Iced Ube Latte", slides: [
            "Your ingredients",
            "1 tbsp ube paste\nFollow for more!",
            "Almond milk 180ml",
            "2 shots espresso",
            "Directions:\nWhisk the milk and paste.\nPour in espresso."
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map { $0.name.lowercased() } == ["ube paste", "almond milk", "espresso"])
        #expect(draft.drink.items.map(\.amount) == [1, 180, 2])
        #expect(draft.drink.steps == ["Whisk the milk and paste.", "Pour in espresso."])
        #expect(!draft.isCompleteForSocialSave && result.draftSource == .photos)
    }

    @Test func unrelatedSpeechAndCardsCannotEnlargeACompleteCaption() throws {
        let text = "Chicory Latte\n2 shots espresso\n1 cup milk\nIce\nA pinch of salt\nStir until cold.\nServe."
        let result = SocialReader.read(source: short, caption: text, supplemental: [
            .init(kind: .frame, position: 1, text: "2 tbsp vanilla syrup\nLooking for your next drink?"),
            .init(kind: .speech, position: 3, text: "Add two tablespoons of syrup. Join us next week!")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map { $0.name.lowercased() } == ["espresso", "milk", "ice", "salt"])
        #expect(draft.drink.steps == ["Stir until cold.", "Serve."])
        #expect(draft.sourceText.isEmpty && !draft.isCompleteForSocialSave)
    }

    @Test func anIngredientListWithoutInstructionsDoesNotGainAStandardMethod() throws {
        let media: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "Lavender Latte\nFull recipe in the caption"),
            .init(kind: .frame, position: 1, text: "Follow for more drinks"),
            .init(kind: .frame, position: 4, text: "1 tsp lavender syrup\nMilk: 130 ml")
        ]
        let result = SocialReader.read(source: short, caption: "Tomorrow’s drink! #coffeetime", supplemental: media)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Lavender Latte")
        #expect(draft.drink.items.map(\.amount) == [1, 130])
        #expect(!draft.drink.hasMethod && !draft.isCompleteForSocialSave)
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
    }

    @Test func menusAndCafeOrdersAreNotRecipesOnAnySurface() {
        let menus = [
            "Coffee Menu\n12 oz hazelnut latte $4.50\n16 oz iced mocha $5.50\nAdd a shot for $1",
            "Cinnamon Latte\n12 oz small\n16 oz large\nAdd vanilla for 50 cents.",
            "Roaster Coffee\n4.50 cappuccino\n6.50 mocha\nAdd oat milk for 1.00",
            "Cocoa Latte\n8 oz cappuccino\n16 oz mocha\nMilk alternatives +$0.90",
            "Coffee prices\n250ml latte 65 MXN\n350ml cold brew 80 MXN",
            "Coffee Menu\n2 shots espresso\n120 ml milk\nAdd syrup $1.00",
        ]
        for text in menus {
            #expect(SocialReader.read(source: short, caption: text).recipes.isEmpty)
            #expect(read("Choose your order", slides: [text]).recipes.isEmpty)
            let combined = SocialReader.read(source: short, caption: "📍 Quiet Corner Coffee | Liverpool", supplemental: [
                .init(kind: .frame, position: 3, text: text),
                .init(kind: .speech, position: 1, text: "My order was a small latte. It's delicious!")
            ])
            #expect(combined.recipes.isEmpty && combined.cafes.first?.name == "Quiet Corner Coffee")
        }
    }

    @Test func aPriceAndARealMeasuredRecipeCanCoexist() throws {
        let caption = "Recreate a $7 drink at home!\nRecipe: Elderflower Tea\n180 ml green tea\n15 ml elderflower syrup\nShake and serve."
        let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(draft.drink.name == "Elderflower Tea")
        #expect(draft.drink.items.map(\.name) == ["green tea", "elderflower syrup"])
        #expect(draft.drink.steps == ["Shake and serve."])
    }

    @Test func variantTranscriptsCannotIncreaseDosesOrHideADifferentNumber() throws {
        func parse(_ repeated: String) -> SocialFindings {
            SocialReader.read(source: short, caption: "Cardamom Cold Brew", supplemental: [
                .init(kind: .frame, position: 2, text: "15 ml date syrup\n120 ml oat milk"),
                .init(kind: .speech, position: 2, text: "Add fifteen milliliters of date syrup. Froth one hundred and twenty milliliters of oat milk."),
                .init(kind: .speech, position: 3, text: repeated)
            ])
        }
        let matching = parse("Add 15 ml date syrup. Froth 120ml oat milk.")
        let first = try #require(matching.recipes.first)
        #expect(first.drink.items.map(\.amount) == [15, 120])
        #expect(first.drink.steps.count == 2 && first.warnings.count == 1)
        for phrase in ["Add fifty milliliters of date syrup.", "Add 50 ml date syrup."] {
            let result = parse(phrase)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [15, 120])
            #expect(draft.warnings.contains { $0.contains("15") && $0.contains("50") && $0.contains("date syrup") })
            #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
        }
    }

    @Test func repeatedVisualRowsCannotHideALateDifferenceInSpeech() throws {
        var data = (0..<75).map { tick in
            SocialEvidence(kind: .frame, position: tick, text: "2 shots espresso\n165 ml milk\n15 ml date syrup\nStir.")
        }
        data.append(.init(kind: .speech, position: 78, text: "Add fifty milliliters of date syrup."))
        let result = SocialReader.read(source: short, caption: "Date Latte", supplemental: data)
        let item = try #require(result.recipes.first)
        #expect(item.drink.items.map(\.amount) == [2, 165, 15] && item.drink.steps == ["Stir."])
        #expect(item.warnings.contains { $0.contains("date syrup") && $0.contains("50") })
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
    }

    @Test func aCapacityIsNeverAnIngredientOrAPrivateSave() {
        for name in ["camp cup", "cups with lids", "steel flask", "iced glass", "carafe", "vacuum bottle", "travel thermos"] {
            let size = RecipePortion.parse("14 oz " + name)
            #expect(size.isMeasuredVessel)
            let ad = "Trail Mocha\n14 oz \(name)\nPour in a hot drink. Shop the collection."
            let output = SocialReader.read(source: short, caption: ad)
            #expect(output.recipes.isEmpty)
            var ticket = SocialTicket(owner: "guest", source: short, findings: output)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        #expect(!RecipePortion.parse("1 cup brewed tea").isMeasuredVessel)
        #expect(!RecipePortion.parse("3 peanut butter cups").isMeasuredVessel)
    }

    @Test func aShopListingCannotAutoFileEvenWhenTheCopyIncludesImperatives() throws {
        let products = ["Espresso Blends Coffee\n250 g ground coffee\n500 g coffee beans\nBrew at home.\nShips worldwide.",
                        "Drift Tea\n10 oz travel cup\n18 oz tea flask\nShake before serving.\nBuy today!",
                        "Roaster Latte\n1 kg house roast\n500 g single origin\nBrew a cup. Use coupon WINTER"]
        for text in products {
            let written = SocialReader.read(source: short, caption: text)
            #expect(written.recipes.isEmpty)
            #expect(read("New arrivals", slides: [text]).recipes.isEmpty)
            let post = SocialReader.read(source: short, caption: "Just released!", supplemental: [
                .init(kind: .frame, position: 1, text: text)
            ])
            #expect(post.recipes.isEmpty)
        }
        let real = "Recipe: Melon Tea\n50 ml melon nectar\n80 ml tea\nStir and serve.\nUse coupon WINTER"
        let result = SocialReader.read(source: short, caption: real)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.count == 2 && recipe.drink.steps == ["Stir and serve."])
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func explicitIngredientSectionsKeepUnmeasuredSolidsAndMethodOrder() throws {
        let result = SocialReader.read(source: short, caption: """
            Blackberry Smoothie
            Ingredients:
            125 ml almond milk
            85 g frozen blackberries
            Crushed pumpkin seeds
            Method:
            Blend the berries with milk.
            Top with seeds.
            """)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["almond milk", "frozen blackberries", "Crushed pumpkin seeds"])
        #expect(recipe.drink.items.last?.amount == nil && recipe.drink.steps.count == 2)
    }

    @Test func exactWordingCanComeFromAFirstPersonNarratorInsteadOfAHeading() throws {
        let draft = try #require(SocialReader.read(source: short, caption: "For busy mornings", supplemental: [
            .init(kind: .speech, position: 0, text: "Here's how I prepare my Peach Chai."),
            .init(kind: .speech, position: 4, text: "Blend 75 milliliters of juice and"),
            .init(kind: .speech, position: 7, text: "one cup of black tea."),
            .init(kind: .speech, position: 13, text: "Serve over ice.")
        ]).recipes.first)
        #expect(draft.drink.name == "Peach Chai")
        #expect(draft.drink.items.map(\.amount) == [75, 1])
        #expect(draft.drink.steps.count == 2)
    }

    @Test func aSecondExplicitDrinkHeaderSeparatesItsAmountsAndMethodEvenForUnfamiliarNames() throws {
        let caption = "Earl Grey Tea\n4 g tea leaves\n185 ml water\nSteep for five minutes.\n\n" +
            "Drink: Azure Mist\n12 ml lychee nectar\n135 ml water\nShake with ice."
        let result = SocialReader.read(source: short, caption: caption)
        #expect(result.recipes.map(\.drink.name) == ["Earl Grey Tea", "Azure Mist"])
        #expect(result.recipes.map { $0.drink.items.map(\.amount) } == [[4, 185], [12, 135]])
        #expect(result.recipes.map { $0.drink.steps.count } == [1, 1])
        #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
    }

    @Test func aTiedTimestampCanUseLaterCorroborationWithoutDuplicatingAStep() throws {
        let draft = try #require(SocialReader.read(source: short, caption: "Saffron Tea\n180 ml water\n4 g tea leaves", supplemental: [
            .init(kind: .speech, position: 1, text: "Add ⅓ teaspoon of syrup."),
            .init(kind: .speech, position: 1, text: "Steep the leaves."),
            .init(kind: .speech, position: 4, text: "Add 0.333333 tsp syrup.")
        ]).recipes.first)
        #expect(draft.warnings.count == 1)
        #expect(draft.drink.steps == ["Steep the leaves.", "Add ⅓ teaspoon of syrup."])
        #expect(draft.drink.items.count == 3 && draft.drink.items.last?.amount == 1.0 / 3)
    }

    @Test func genericNumberedMethodsAndLocalUnitsPreserveTheLastPortion() throws {
        for fraction in ["⅜", "⅝", "⅞"] {
            let english = "Basil Smoothie • 85 ml water • 80 g fruit • \(fraction) tsp basil 1) Blend until smooth. 2) Serve cold."
            let french = "Basil Smoothie\nIngrédients : 85 ml de water + 80 g de fruit + \(fraction) c. à caf\u{e9} de basil. Mélangez le tout. Servez froid."
            for text in [english, french] {
                let draft = try #require(SocialReader.read(source: short, caption: text).recipes.first)
                #expect(draft.drink.items.map(\.name) == ["water", "fruit", "basil"])
                #expect(draft.drink.items.last?.amount == RecipePortion.parse(fraction + " tsp basil").amount)
                #expect(draft.drink.items.last?.unit == "tsp")
                #expect(draft.drink.steps.count == 2 && !draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func aRepeatedTitleCardCannotReorderAnAlreadyOrderedInstructionBlock() throws {
        let result = SocialReader.read(source: short, caption: "Melon Tonic\n120 ml tonic water\n50 ml juice", supplemental: [
            .init(kind: .speech, position: 1, text: "Add one teaspoon of agave. Stir the juice."),
            .init(kind: .frame, position: 4, text: "Add 1 tsp agave.")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.steps == ["Add one teaspoon of agave.", "Stir the juice."])
    }

    @Test func aDrinkAndAnUnrelatedFoodRecipeMustNotBecomeTwoDrinks() throws {
        let result = SocialReader.read(source: short, caption: """
            Lemon Tea
            120 ml black tea
            15 ml lemon juice
            Stir over ice.
            Recipe: Mini Waffles
            80 g flour
            45 g butter
            Mix well.
            """)
        let draft = try #require(result.recipes.first)
        #expect(result.recipes.count == 1 && draft.drink.name == "Lemon Tea")
        #expect(draft.drink.items.map(\.name) == ["black tea", "lemon juice"])
    }

    @Test func automaticImportRequiresMoreThanOneUnclearServingOrHashtag() {
        let samples = [
            "Coastal Latte\n250 g espresso beans\nBrew it every morning. #ad",
            "Holiday Coffee\n2 oz sample size\nTry a new roast.\nBrew an adventure!",
            "Festival Tea\n14 oz tea\nStir up a new tradition.\n#sponsored"
        ]
        for caption in samples {
            var ticket = SocialTicket(owner: "guest", source: short, findings: SocialReader.read(source: short, caption: caption))
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aSpokenQuantityMustNotJoinAnUnrelatedSubtitle() throws {
        let caption = "Fig Latte\n120 ml milk\n2 shots espresso"
        let a = SocialEvidence(kind: .speech, position: 1, text: "1 tsp", channel: .spoken)
        let b = SocialEvidence(kind: .speech, position: 2, text: "vanilla", channel: .timed)
        let method = SocialEvidence(kind: .speech, position: 5, text: "Stir until creamy.", channel: .spoken)
        let split = SocialReader.read(source: short, caption: caption, supplemental: [a, b, method])
        let draft = try #require(split.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["milk", "espresso"])
        var continued = b
        continued.channel = .spoken
        let joined = SocialReader.read(source: short, caption: caption, supplemental: [a, continued, method])
        #expect(joined.recipes.first?.drink.items.last?.name == "vanilla")
        let partialBatch: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "papaya syrup"),
            .init(kind: .speech, position: 2, text: "To make papaya syrup, simmer 10 minutes. Add a cup", channel: .spoken),
            .init(kind: .speech, position: 3, text: "of sugar and let dissolve.", channel: .timed)
        ]
        #expect(SocialRecipeDrafts.read(source: short, caption: "", evidence: partialBatch) == nil)
    }

    @Test func preparationNamesAndHeadersAreSeparatedFromPortions() throws {
        for type in ["Hojicha", "Hot Chocolate", "Flat White", "Espresso Fizz", "French Press"] {
            let caption = "Honey \(type)\nWhat you’ll need:\n1 tsp honey\n1 cup milk\nWhisk to combine."
            let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
            #expect(draft.drink.name == "Honey " + type)
            #expect(draft.drink.items.map(\.name) == ["honey", "milk"])
        }
    }

    @Test func separatorsBetweenMeasuredRowsAreNotFractionsOrEquivalentUnits() throws {
        let caption = "Pear Tea: 1/2 tsp ginger / 1 cup juice / 2 g oolong. Stir well."
        let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["ginger", "juice", "oolong"])
        #expect(draft.drink.items.map(\.amount) == [0.5, 1, 2])
        let paired = "Apple Tea\n4 oz / 120 ml apple juice\n1 tsp honey\nStir well."
        let tea = try #require(SocialReader.read(source: short, caption: paired).recipes.first)
        #expect(tea.drink.items.count == 2 && tea.drink.items.first?.amount == 120)
    }

    @Test func reversedPortionsRemainInTheirOwnServingWhenNamesAlsoDescribeDrinks() throws {
        let message = """
            Saffron Latte
            Black tea: 100 ml
            Pear syrup: ½ tsp
            Shake with ice.
            Drink: Rosemary Mist
            Apple syrup: 5 ml
            Espresso: 2 shots
            Stir gently.
            """
        let findings = SocialReader.read(source: short, caption: message)
        #expect(findings.recipes.map(\.drink.name) == ["Saffron Latte", "Rosemary Mist"])
        #expect(findings.recipes.map { $0.drink.items.map(\.name) } == [["Black tea", "Pear syrup"], ["Apple syrup", "Espresso"]])
        #expect(findings.recipes.map { $0.drink.items.map(\.amount) } == [[100, 0.5], [5, 2]])
        #expect(findings.recipes.map { $0.drink.steps } == [["Shake with ice."], ["Stir gently."]])
    }

    @Test func reverseLabelsDoNotLinkAQuantityAcrossAnUnrelatedChannel() throws {
        let media: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "Lemon Hojicha\nRoasted tea: 105 ml"),
            .init(kind: .speech, position: 1, text: "Citrus syrup: 2 tsp", channel: .timed),
            .init(kind: .speech, position: 2, text: "2 g", channel: .spoken),
            .init(kind: .speech, position: 2, text: "cinnamon", channel: .timed),
            .init(kind: .speech, position: 3, text: "Stir well.", channel: .spoken)
        ]
        let draft = try #require(SocialReader.read(source: short, caption: "", supplemental: media).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["Roasted tea", "Citrus syrup"])
        #expect(draft.drink.items.map(\.amount) == [105, 2] && draft.drink.steps == ["Stir well."])
        let inline = "Pistachio Latte: 1½ tbsp pistachio butter, 3 oz oat milk. Whisk thoroughly."
        let written = try #require(SocialReader.read(source: short, caption: inline).recipes.first)
        #expect(written.drink.name == "Pistachio Latte")
        #expect(written.drink.items.map(\.amount) == [1.5, 3])
    }

    @Test func aProductOfferAndAmbientTalkAreNotIngredientLists() {
        let ads = ["Blueberry Latte\n16 oz travel mug\n2 cups for the price of one\nShop now",
                   "Honey Tea\n2 cups sold today\nAdd to cart.\nFollow for more.",
                   "Cherry Mocha\n3 minutes ago\n14 servings sold\nStir up your morning."]
        for caption in ads {
            #expect(SocialReader.read(source: short, caption: caption).recipes.isEmpty)
        }
    }

    @Test func storeSizesAndCheckoutActionsAreNotDosesOrMethods() {
        let listings = [
            "Brewed Coffee\n12 oz coffee beans\n8 oz sample bag\nAdd to your cart.",
            "Lemon Tea\n300 ml hot\n450 ml iced\nStir up your morning!",
            "Ground Coffee\n250 g dark roast\n500 g house blend\nAdd to basket.",
            "Salted Latte\n8 oz cans\n16 oz cans\nServe chilled.",
            "House Coffee\n100 g roast\n200 g beans\nStir up your morning!",
            "Dark Coffee\n80 g pouch\n250 g sample pouches\nBrew it yourself!"
        ]
        for text in listings {
            #expect(SocialReader.read(source: short, caption: text).recipes.isEmpty)
            #expect(SocialReader.read(source: short, caption: "", supplemental: [
                .init(kind: .frame, position: 0, text: text)
            ]).recipes.isEmpty)
        }
    }

    @Test func anIngredientSectionCanIncludeGarnishesButNeverTheAudienceOrAPromotion() throws {
        for text in ["Thanks everyone", "Giveaway ends tomorrow", "Welcome back", "Our next drop tomorrow",
                     "Stir up your Sunday!", "Mix it up in store"] {
            let caption = "Recipe: Herb Tea\nIngredients:\n160 ml hot water\n3 g tea leaves\nFresh mint\n" +
                text + "\nMethod:\nSteep for 5 minutes."
            let result = SocialReader.read(source: short, caption: caption)
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["hot water", "tea leaves", "Fresh mint"])
            #expect(recipe.drink.steps == ["Steep for 5 minutes."])
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aSpacedRangeStaysWholeAndMixedFractionsRetainTheirInteger() throws {
        for dose in ["1 - 2", "1.5 – 2.5", "⅜ — ⅞", "1,5 to 2"] {
            let caption = "Oat Latte\n125 ml oat milk\n" + dose + " tsp maple syrup\nStir until smooth."
            let result = SocialReader.read(source: short, caption: caption)
            let recipe = try #require(result.recipes.first)
            let item = try #require(recipe.drink.items.first { $0.name == "maple syrup" })
            #expect(item.amount == nil && item.quantity == dose + " tsp")
            #expect(!recipe.isCompleteForSocialSave)
        }
        for (dose, expected) in [("1 and 1/2", 1.5), ("2 and ¼", 2.25), ("1 y 3/4", 1.75),
                                 ("one and 1/2", 1.5), ("1 and a quarter", 1.25), ("2 and a half", 2.5),
                                 ("1,5", 1.5), ("1½", 1.5), ("0.625", 0.625)] {
            let caption = "Winter Mocha\n125 ml oat milk\n" + dose + " tsp ginger\nStir until smooth."
            let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
            #expect(recipe.drink.items.map(\.amount) == [125, expected])
        }
    }

    @Test func aPossibleThousandsSeparatorRequiresReviewAndRetainsTheOriginalDose() throws {
        for (line, dose) in [("1,000 ml water", "1,000 ml"), ("2.500 ml water", "2.500 ml"),
                             ("water: 2.375 ml", "2.375 ml"), ("water - 1,500 ml", "1,500 ml"),
                             ("1,000 liters water", "1,000 liters")] {
            let text = "Mint Tea\n" + line + "\n8 g tea leaves\nSteep for 4 minutes."
            let findings = SocialReader.read(source: short, caption: text)
            let recipe = try #require(findings.recipes.first)
            let water = try #require(recipe.drink.items.first { $0.name == "water" })
            #expect(water.amount == nil && water.quantity == dose)
            var ticket = SocialTicket(owner: "guest", source: short, findings: findings)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.draftForConfirmation == nil)
        }
    }

    @Test func aCompleteWrittenRecipeSurvivesAnUnrelatedPromotionOnScreen() throws {
        let caption = "Autumn Latte\n115 ml milk\n2 shots espresso\nStir over ice."
        let result = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .frame, position: 9, text: "Buy now!\nAdd to your basket")
        ])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [115, 2])
        #expect(recipe.drink.steps == ["Stir over ice."] && !recipe.isCompleteForSocialSave)
    }

    @Test func disputedOrEquivalentDosesInAnIngredientNameRequireReview() throws {
        for amount in ["1 tbsp or 2 tsp", "1 tsp / 5 ml", "1 tsp (or more)"] {
            let text = "Plum Tea\n150 ml green tea\n" + amount + " honey\nStir to combine."
            let findings = SocialReader.read(source: short, caption: text)
            let recipe = try #require(findings.recipes.first)
            #expect(!recipe.isCompleteForSocialSave)
        }
    }

    @Test func aFormattedListCannotEnableOneTapSavingOfAmbiguousDoses() throws {
        let captions = [
            "Citrus Tea - 2 g green tea - 1 tsp syrup - 1,000 ml water 1. Heat the water. 2. Stir well.",
            "Recipe for Citrus Tea:\n- 2 g green tea\n- 1 tsp syrup\n- 1,000 ml water\nStir well.",
            "Citrus Tea: • 2 g green tea • 1 tsp syrup • 1,000 ml water 1. Stir well.",
            "Citrus Tea\n2 g green tea\n1,000 ml water (filtered)\nStir well."
        ]
        for caption in captions {
            let findings = SocialReader.read(source: short, caption: caption)
            let recipe = try #require(findings.recipes.first)
            let item = try #require(recipe.drink.items.first { $0.name.hasPrefix("water") })
            #expect(item.amount == nil && item.quantity == "1,000 ml")
            let ticket = SocialTicket(owner: "guest", source: short, findings: findings)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
            #expect(!recipe.isCompleteForSocialSave)
        }
    }

    @Test func fractionsInSpeechNeverTurnIntoHundreds() throws {
        for (dose, expected) in [("two and one half", 2.5), ("one and one quarter", 1.25),
                                 ("a half", 0.5), ("one half", 0.5), ("one quarter", 0.25),
                                 ("twenty-one and a half", 21.5), ("one hundred and five", 105)] {
            let findings = SocialReader.read(source: short, caption: "Jasmine Tea\n2 g tea leaves", supplemental: [
                .init(kind: .speech, position: 0, text: "Add " + dose + " teaspoons of honey. Stir well.")
            ])
            let draft = try #require(findings.recipes.first)
            #expect(draft.drink.items.first { $0.name == "honey" }?.amount == expected)
        }
    }

    @Test func multipleMeasurementsAreNeverLostFromALongerRecipe() throws {
        for dose in ["2 x 30 ml", "2 × 30 ml", "1 tsp / 5 ml"] {
            let text = "Jasmine Tea\n2 g tea leaves\n175 ml water\n" + dose + " syrup\nStir well."
            let draft = try #require(SocialReader.read(source: short, caption: text).recipes.first)
            let last = try #require(draft.drink.items.first { $0.name == "syrup" })
            #expect(last.amount == nil && last.quantity == dose)
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func conflictingSpokenBatchAmountsKeepTheNamedIngredientAndRequireReview() throws {
        let title = SocialEvidence(kind: .frame, position: 0, text: "Fig syrup")
        let words = "For fig syrup simmer 8 minutes. Add one cup of cane sugar and let it dissolve."
        let track = SocialEvidence(kind: .speech, position: 2, text: words, channel: .timed)
        let audio = SocialEvidence(kind: .speech, position: 2,
                                   text: words.replacingOccurrences(of: "one cup", with: "two cups"), channel: .spoken)
        let result = SocialReader.read(source: short, caption: "", supplemental: [title, audio, track])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.contains { $0.name == "cane sugar" && $0.amount == 1 })
        #expect(recipe.warnings.contains { $0.contains("1 cup") && $0.contains("2 cups") })
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
    }

    @Test func narratedTitlesCanDescribeAnUnfamiliarDrinkAndStartTheMethodInOneBreath() throws {
        for (first, name) in [("We’re sipping a Midnight Garden.", "Midnight Garden"),
                              ("Today I'm preparing an Iced Elderflower Tea.", "Iced Elderflower Tea"),
                              ("Drink: Velvet Orchard", "Velvet Orchard")] {
            let evidence: [SocialEvidence] = [
                .init(kind: .speech, position: 1, text: first),
                .init(kind: .speech, position: 6, text: "Mix one cup of green tea with"),
                .init(kind: .speech, position: 8, text: "two teaspoons of raspberry juice."),
                .init(kind: .speech, position: 12, text: "Serve over ice.")
            ]
            let result = SocialReader.read(source: short, caption: "", supplemental: evidence)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name == name)
            #expect(draft.drink.items.map(\.amount) == [1, 2])
            #expect(draft.drink.steps == ["Mix one cup of green tea with two teaspoons of raspberry juice.", "Serve over ice."])
            #expect(!draft.isCompleteForSocialSave)
        }
        let stream = "To brew this Citrus Tea, start with 120 ml black tea. Add two teaspoons of lime juice. Stir well."
        let result = SocialReader.read(source: short, caption: "", supplemental: [
            .init(kind: .speech, position: 0, text: stream)
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Citrus Tea" && draft.drink.items.map(\.amount) == [120, 2])
        #expect(draft.drink.steps.map { $0.lowercased() } == ["start with 120 ml black tea.", "add two teaspoons of lime juice.", "stir well."])
    }

    @Test func introductionsAndDecimalCommasCanUseTheSameLanguageAsTheMethod() throws {
        let media = SocialEvidence(kind: .speech, position: 0,
            text: "Hoy hacemos un Matcha Helado. Añade 1,25 g de matcha y 85 ml de agua. Mezcla bien.")
        let drink = try #require(SocialReader.read(source: short, caption: "", supplemental: [media]).recipes.first)
        #expect(drink.drink.name == "Matcha Helado")
        #expect(drink.drink.items.map(\.name) == ["matcha", "agua"])
        #expect(drink.drink.items.map(\.amount) == [1.25, 85])
        let written = "Recette: Brume du Matin\n95 ml de lait\n0,25 g de cacao\nMélangez vigoureusement."
        let recipe = try #require(SocialReader.read(source: short, caption: written).recipes.first)
        #expect(recipe.drink.name == "Brume du Matin")
        #expect(recipe.drink.items.map(\.amount) == [95, 0.25])
    }

    @Test func newNamesNeedIndependentDosesADrinkClueAndAMethod() throws {
        let title = "Quiet Harbor"
        let text = "180 ml coconut water\n1 tsp ginger juice"
        let method = "Shake and serve over ice."
        let recipe = SocialReader.read(source: short, caption: text, supplemental: [
            .init(kind: .frame, position: 0, text: title),
            .init(kind: .speech, position: 3, text: method)
        ])
        let draft = try #require(recipe.recipes.first)
        #expect(draft.drink.name == title && draft.drink.steps == [method])
        #expect(draft.drink.items.map(\.amount) == [180, 1])
        #expect(!draft.isCompleteForSocialSave)
        for other in [title, title + "\n" + text, text + "\n" + method,
                      "Spring Picnic\n2 g flour\n3 g berries\nMix well.",
                      "Quiet Harbor\n90 ml fruit juice\nShake and serve over ice."] {
            #expect(SocialReader.read(source: short, caption: other).recipes.isEmpty)
        }
        let conflict = SocialReader.read(source: short, caption: title + "\n" + text + "\n" + method, supplemental: [
            .init(kind: .speech, position: 5, text: "Add three teaspoons of ginger juice.")
        ])
        let changed = try #require(conflict.recipes.first)
        #expect(changed.drink.items.map(\.amount) == [180, 1])
        #expect(changed.warnings.contains { $0.contains("ginger juice") && $0.contains("3") })
        #expect(SocialTicket(owner: "guest", source: short, findings: conflict).draftForConfirmation == nil)
    }

    @Test func independentPlaceAndBeverageLabelsCanShareOneCaption() throws {
        let caption = "Cafe: Twin Owls | Bath\nDrink: Royal Sunset\n45 ml plum juice\n95 ml water\nShake with ice."
        let result = SocialReader.read(source: short, caption: caption)
        #expect(result.cafes.map(\.name) == ["Twin Owls"])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name == "Royal Sunset")
        #expect(recipe.drink.items.map(\.amount) == [45, 95])
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func secondaryHeadingsCannotConsumeIngredientsOrResolveConflictingNames() throws {
        let caption = "Mulberry Tea\n5 g tea leaves\n120 ml water\nWhole Milk\nSteep until strong."
        let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["tea leaves", "water", "Whole Milk"])
        let cards: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "Orange Blossom"),
            .init(kind: .frame, position: 2, text: "Crimson Horizon"),
            .init(kind: .frame, position: 5, text: "150 ml lime juice\n10 ml cordial"),
            .init(kind: .speech, position: 8, text: "Shake to combine.")
        ]
        #expect(SocialReader.read(source: short, caption: "", supplemental: cards).recipes.isEmpty)
    }

    @Test func contradictoryAmountsInsideNarrationRequireReviewEvenWithoutAPreview() throws {
        let caption = "Sesame Tea\n135 ml milk\n1 tsp sesame paste\nStir gently."
        let challenges = [
            ("Use two teaspoons of sesame paste per serving.", "sesame paste", "1 tsp", "2 teaspoons"),
            ("I use only 95 ml of milk for my cup.", "milk", "135 ml", "95 ml"),
            ("Recipe card showing 3 tbsp sesame paste.", "sesame paste", "1 tsp", "3 tbsp")
        ]
        for (line, ingredient, first, other) in challenges {
            let result = SocialReader.read(source: short, caption: caption, supplemental: [
                .init(kind: .speech, position: 7, text: line)
            ])
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.amount) == [135, 1])
            #expect(recipe.warnings.contains { $0.contains(ingredient) && $0.contains(first) && $0.contains(other) })
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aNearbyNumberAndASimilarIngredientDoNotDisputeTheExactDose() throws {
        let text = "Bergamot Tea\n120 ml milk\n2 g black tea\nSteep for 2 minutes."
        let result = SocialReader.read(source: short, caption: text, supplemental: [
            .init(kind: .speech, position: 2, text: "For the foam I use 15 g milk powder."),
            .init(kind: .speech, position: 4, text: "I use 120 milliliters of milk."),
            .init(kind: .frame, position: 6, text: "Brew time 3 minutes | milk alternative")
        ])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [120, 2])
        #expect(!recipe.warnings.contains { $0.contains("mentions") })
    }

    @Test func aStructuredCaptionCanDisagreeWithAnUnlabelledSpokenIngredient() throws {
        let text = "Recipe for Walnut Coffee:\n- 120 ml cold brew\n- 8 ml walnut syrup\nMix the two."
        let result = SocialReader.read(source: short, caption: text, supplemental: [
            .init(kind: .speech, position: 5, text: "I used twelve milliliters of walnut syrup today.")
        ])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.warnings.contains { $0.contains("walnut syrup") && $0.contains("8 ml") && $0.contains("12 milliliters") })
        let ticket = SocialTicket(owner: "guest", source: short, findings: result)
        #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
    }

    @Test func visualColumnsContainSeparateDosesAndNavigationIsNotAnIngredient() throws {
        for separator in [" | ", "｜"] {
            let result = SocialReader.read(source: short, caption: "Juniper Tonic\nSwipe for ingredients", supplemental: [
                .init(kind: .frame, position: 0, text: "2 tsp syrup" + separator + "40 ml grape juice"),
                .init(kind: .frame, position: 4, text: "90 ml tonic water"),
                .init(kind: .speech, position: 7, text: "Stir with a spoon.")
            ])
            let drink = try #require(result.recipes.first?.drink)
            #expect(drink.items.map(\.name) == ["syrup", "grape juice", "tonic water"])
            #expect(drink.items.map(\.amount) == [2, 40, 90])
            #expect(drink.steps == ["Stir with a spoon."])
        }
    }

    @Test func foodLabelsAreNotRecipesButNamedIngredientsRemainAvailable() throws {
        let data = [
            SocialEvidence(kind: .frame, position: 1, text: "Nut beverage\n4 g protein\n5 g carbs"),
            SocialEvidence(kind: .frame, position: 6, text: "Low fat\n7 g protein\n3 g fiber")
        ]
        #expect(SocialReader.read(source: short, caption: "Choosing milk for coffee", supplemental: data).recipes.isEmpty)
        let caption = "Berry Smoothie\n125 ml milk\n20 g protein powder\nBlend well."
        let recipe = try #require(SocialReader.read(source: short, caption: caption, supplemental: data).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["milk", "protein powder"])
        #expect(recipe.drink.items.map(\.amount) == [125, 20])
    }

    @Test func finalPreparationCommandsSurviveWithinASentenceSequence() throws {
        let pairs = [
            ("Honey Mocha\n80 ml milk\n1 tsp honey\nHeat the milk. Stir in honey. Sprinkle with nutmeg.",
             ["Heat the milk.", "Stir in honey.", "Sprinkle with nutmeg."]),
            ("Chocolate Latte\n95 ml milk\n5 g cocoa\nMix well. Dust with cocoa.",
             ["Mix well.", "Dust with cocoa."]),
            ("Te de Menta\n200 ml agua\n2 g menta\nCalienta el agua. Añade la menta. Cuela y sirve.",
             ["Calienta el agua.", "Añade la menta.", "Cuela y sirve."])
        ]
        for (text, steps) in pairs {
            let recipe = try #require(SocialReader.read(source: short, caption: text).recipes.first)
            #expect(recipe.drink.steps == steps)
        }
    }

    @Test func personalEndorsementsCannotBecomePartOfAReusableMethod() throws {
        let message = "Apple syrup for tea and more\n1 cup apple juice\n2 tbsp sugar\nSimmer for five minutes. I love this one! Follow me for tips."
        let recipe = try #require(SocialReader.read(source: short, caption: message).recipes.first)
        #expect(recipe.drink.steps == ["Simmer for five minutes."])
        let shelfLife = "Honey Syrup\n100 ml water\n80 g honey\nStir over low heat. Store chilled for two days."
        let batch = try #require(SocialReader.read(source: short, caption: shelfLife).recipes.first)
        #expect(batch.drink.steps.joined(separator: " ").contains("Store chilled for two days."))
    }

    @Test func mediaDescriptionsCanRepeatTheTitleButCannotOverrideWrittenQuantities() throws {
        let caption = "Clove Chai\n100 ml tea\n4 tsp clove syrup\nStir very gently."
        for wrapper in ["An ingredient list for ", "A recipe card for ", "A photo of the recipe for "] {
            let details = wrapper + "Clove Chai. 100 ml tea, 9 tsp clove syrup."
            let result = SocialReader.read(source: short, caption: caption, supplemental: [
                .init(kind: .frame, position: 0, text: details)
            ])
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [100, 4])
            #expect(draft.warnings.contains { $0.contains("4 tsp") && $0.contains("9 tsp") })
            #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
        }
        let next = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .frame, position: 0, text: "Citrus Tea\n200 ml tea\n14 tsp clove syrup\nShake well.")
        ])
        #expect(next.recipes.first?.warnings.contains { $0.contains("14 tsp") } == false)
    }

    @Test func captionInstructionsStayWithTheNamedPhotoRecipe() throws {
        let lemon = "Lemon Syrup\n120 ml water\n90 g sugar\nHeat until clear.\nLet cool and store in a bottle."
        let pine = "Pine Syrup\n130 ml water\n80 g sugar\nStir until dissolved.\nCool."
        let both = [lemon, pine]
        let untouched = read("Two syrups. Only strain after cooling if needed.", slides: both)
        #expect(untouched.recipes.map(\.drink.steps) ==
                [["Heat until clear.", "Let cool and store in a bottle."], ["Stir until dissolved.", "Cool."]])
        let scoped = read("For Pine Syrup: Filter through a sieve.\nFor Lemon Syrup: Refrigerate overnight.", slides: both)
        #expect(scoped.recipes.first?.drink.steps.last == "Refrigerate overnight.")
        #expect(scoped.recipes.last?.drink.steps.last == "Filter through a sieve.")
        #expect(scoped.recipes.allSatisfy { $0.drink.steps.count == 3 })
        #expect(scoped.recipes.allSatisfy { !$0.isCompleteForSocialSave })
    }

    @Test func consecutiveMethodCardsKeepTheirExactWordingAndStopBeforeTheNextDrink() throws {
        let recipe = read("Two drinks", slides: [
            "Pear Chai\n60 ml pear juice | 110 ml tea",
            "Warm gently.\nStir with a spoon.",
            "Strain into a glass.\nChill for one hour.",
            "Pear Mocha\n120 ml milk\n1 tsp cocoa\nWhisk until smooth."
        ])
        #expect(recipe.recipes.map(\.drink.name) == ["Pear Chai", "Pear Mocha"])
        #expect(recipe.recipes.first?.drink.steps == ["Warm gently.", "Stir with a spoon.", "Strain into a glass.", "Chill for one hour."])
        #expect(recipe.recipes.last?.drink.steps == ["Whisk until smooth."])
        let single = read("Pear Chai", slides: ["Pear Chai\n60 ml pear juice | 110 ml tea\nPour into a cup."])
        #expect(single.recipes.first?.drink.items.map(\.amount) == [60, 110])
    }

    @Test func captionsCannotCreateARecipeAcrossADeletedCardOrAnUnrelatedScene() throws {
        let post = read("Two flavors", slides: [
            "Sand Dune Latte\n130 ml milk\n2 shots espresso",
            "Weekend memories",
            "Sprinkle with sugar."
        ])
        #expect(post.recipes.first?.drink.steps.isEmpty == true)
        let other = read("For a different drink: Top with whipped cream.", slides: [
            "Quartz Tea\n130 ml tea\n1 tsp honey\nStir well."
        ])
        #expect(other.recipes.first?.drink.steps == ["Stir well."])
        #expect(SocialVisualEvidence.measuredColumns("100 ml water | 3.4 oz") == ["100 ml water | 3.4 oz"])
        #expect(SocialVisualEvidence.measuredColumns("30 ml cordial |") == ["30 ml cordial |"])
    }

    @Test func anIngredientSequenceIsNotPermissionToInventHowToUseEachItem() throws {
        let post = read("Date Cloud Latte", slides: [
            "2 tsp date syrup", "110 ml milk", "Double Espresso\nWhisk", "Oat Foam", "Date Cloud Latte"
        ])
        let recipe = try #require(post.recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [2, 110, 2, nil])
        #expect(recipe.drink.steps == ["Whisk."])
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func contradictoryCardsCannotProduceAnUnqualifiedSingleDraft() throws {
        let post = read("My morning drinks", slides: [
            "Ruby Tea\n70 ml tea\n1 tsp fruit puree\nShake well.",
            "Ruby Tea\n70 ml tea\n3 tsp fruit puree\nShake well."
        ])
        let recipe = try #require(post.recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [70, 1])
        #expect(recipe.warnings.contains { $0.contains("1 tsp") && $0.contains("3 tsp") })
        #expect(SocialTicket(owner: "guest", source: source, findings: post).draftForConfirmation == nil)
    }

    @Test func theNarratedOrderAndTheAuthorsTimerAreNeverRewritten() throws {
        let title = SocialEvidence(kind: .frame, position: 1, text: "Ginger syrup")
        let words = "We are making ginger syrup. Water. Add one cup of sugar. Let it dissolve. Simmer for 11 minutes. Strain into a jar. Refrigerate overnight."
        let speech = SocialEvidence(kind: .speech, position: 3, text: words, channel: .spoken)
        let recipe = try #require(SocialReader.read(source: short, caption: "", supplemental: [title, speech]).recipes.first)
        #expect(recipe.drink.steps == ["Add one cup of sugar.", "Let it dissolve.", "Simmer for 11 minutes.", "Strain into a jar.", "Refrigerate overnight."])
        #expect(recipe.drink.items.map(\.amount) == [nil, nil, 1])
    }

    @Test func collectionRowsAreIngredientsUntilTheCreatorSuppliesAnAction() throws {
        let text = "Vanilla Latte Recipe: - 2 shots espresso - 160 ml milk - stir gently. Peach Tea Recipe: - 1 tsp jam - 150 ml brewed tea - shake well."
        let post = SocialReader.read(source: short, caption: text)
        #expect(post.recipes.map(\.drink.name) == ["Vanilla Latte", "Peach Tea"])
        #expect(post.recipes.map(\.drink.steps) == [["Stir gently."], ["Shake well."]])
        #expect(post.recipes.map { $0.drink.items.map(\.amount) } == [[2, 160], [1, 150]])
    }

    @Test func flatCaptionEquipmentIsExplicitAndNotLimitedToOneTool() throws {
        let heading = "Honey Latte"
        let recipe = "Honey Latte:* 70 ml milk* 1 tsp honey* stir thoroughly"
        for (intro, tool) in [("You need a small whisk", "Small whisk"), ("I use an immersion blender", "Immersion blender")] {
            let result = SocialReader.read(source: short, caption: heading + " " + intro + recipe)
            #expect(result.recipes.first?.drink.tools == [tool])
        }
        let none = SocialReader.read(source: short, caption: heading + " You do not need a milk frother" + recipe)
        #expect(none.recipes.first?.drink.tools == nil)
    }

    @Test func allCapsIngredientAndInstructionAreValidStoryCards() throws {
        let post = read("Cloud Coffee", slides: [
            "1 tsp date syrup", "120 ml MILK", "DOUBLE ESPRESSO", "STIR", "ICE", "Cloud Coffee"
        ])
        let draft = try #require(post.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["date syrup", "milk", "espresso", "ice"])
        #expect(draft.drink.steps.map { $0.lowercased() } == ["stir."])
    }

    @Test func independentlyRepeatedCardsWithEquivalentUnitsRemainOneDraft() throws {
        let post = read("Swirl", slides: [
            "Cotton Chai\n80 ml black tea\n1 tsp pear jam\nStir gently.",
            "Cotton Chai\n80 milliliters black tea\n1 teaspoon pear jam\nStir gently."
        ])
        let draft = try #require(post.recipes.first)
        #expect(post.recipes.count == 1 && draft.warnings.count == 1)
        #expect(draft.drink.items.map(\.amount) == [80, 1])
    }

    @Test func aNamedSpokenSyrupCanUseWeightAndStateItsOwnMethod() throws {
        let title = SocialEvidence(kind: .frame, position: 1, text: "Starfruit syrup")
        let words = "Starfruit syrup. Water. Add 80 grams of cane sugar. Let it dissolve. Simmer for 10 minutes."
        let speech = SocialEvidence(kind: .speech, position: 3, text: words, channel: .spoken)
        let post = SocialReader.read(source: short, caption: "", supplemental: [title, speech])
        let recipe = try #require(post.recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [nil, nil, 80])
        #expect(recipe.drink.items.last?.name == "cane sugar")
        #expect(recipe.drink.steps == ["Add 80 grams of cane sugar.", "Let it dissolve.", "Simmer for 10 minutes."])
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func aNarratedSyrupDisagreementSurvivesChangingUnitType() throws {
        let title = SocialEvidence(kind: .frame, position: 1, text: "Guava syrup")
        let words = "For guava syrup simmer for 7 minutes. Add a cup of sugar and let it dissolve."
        let audio = SocialEvidence(kind: .speech, position: 4, text: words, channel: .spoken)
        let subtitle = SocialEvidence(kind: .speech, position: 4, text: "Add 140 grams of sugar.", channel: .timed)
        let post = SocialReader.read(source: short, caption: "", supplemental: [title, subtitle, audio])
        let recipe = try #require(post.recipes.first)
        #expect(recipe.warnings.contains { $0.contains("1 cup") && $0.contains("140 grams") })
        #expect(SocialTicket(owner: "guest", source: short, findings: post).draftForConfirmation == nil)
    }

    @Test func aNamedPreparationUsesTheStatedLabelAndDose() throws {
        let batch = "Melon Latte Recipe: - peel one melon and cover the peels in a 1:1 ratio with sugar - let rest overnight - brew a double espresso over 12 ml of melon cordial - pour in 100 ml milk."
        let other = " Spice Tea Recipe: - 120 ml tea - 1 tsp cinnamon - stir well."
        let result = SocialReader.read(source: short, caption: batch + other)
        let recipe = try #require(result.recipes.first)
        let portion = try #require(recipe.drink.items.first { $0.componentID != nil })
        #expect(portion.name.ingredientKey == "melon cordial")
        #expect(portion.amount == 12 && portion.unit == "ml")
        #expect(recipe.selected.first?.name.ingredientKey == portion.name.ingredientKey)
        #expect(recipe.selected.first?.items.map(\.amount) == [1, 1])
        #expect(recipe.selected.first?.steps.count == 2)
        #expect(recipe.drink.steps.count == 2)
        let uncertain = batch.replacingOccurrences(of: "1:1", with: "3:2")
        let noGuess = SocialReader.read(source: short, caption: uncertain + other)
        #expect(noGuess.recipes.first?.components.isEmpty == true)
    }

    @Test func aModifierInTheTitleIsNotTheFirstStep() throws {
        for (name, method) in [("Warm Cashew Matcha", "Warm gently."), ("Filter Coffee", "Filter through a paper cone.")] {
            let text = name + "\n85 ml almond milk\n2 g tea\n" + method
            let drink = try #require(SocialReader.read(source: short, caption: text).recipes.first?.drink)
            #expect(drink.name == name)
            #expect(drink.steps == [method])
            #expect(drink.items.map(\.amount) == [85, 2])
        }
    }

    @Test func aComponentCollectionCanNameTheDrinksItGoesWith() throws {
        let result = read("Four homemade syrup recipes for iced tea and cold brew\nSave these ideas.", slides: [
            "SUMMER\nSYRUPS\nFOR TEA",
            "FLOWER CO.\n3 oz (85 g)\nMADE IN THE USA\ndill pollen\n-2 c water\n- 3/4 c raw honey\n- 1.25 tsp dill pollen\nStir until clear.",
            "NORTH STAR\nSALE\ncucumber mint\n1 c. juice\n1 c. honey\n2 tsp mint\nCool completely.",
            "roasted pear\n1 c. pears\n2 c. water\n1/2 c. sugar",
            "Roast the fruit\nat 280° for 17min\nstirring once\nCombine with the other ingredients.",
            "STORE\nVisit our website\nFollow the brand\n1 oz (28 g)\n12 oz coffee mug",
            "nutmeg\n- 1/8 tsp nutmeg\n- 55 ml water\n-1.5 tbsp honey,",
            "Heat gently.\nRemove from heat.\nVisit our store!"
        ])
        #expect(result.recipes.map(\.drink.name) == ["Dill Pollen Syrup", "Cucumber Mint Syrup", "Roasted Pear Syrup", "Nutmeg Syrup"])
        #expect(result.recipes.map { $0.drink.items.map(\.amount) } ==
                [[2, 0.75, 1.25], [1, 1, 2], [1, 2, 0.5], [0.125, 55, 1.5]])
        #expect(result.recipes.allSatisfy { $0.asComponent && !$0.isCompleteForSocialSave && $0.drink.hasMethod })
        #expect(result.recipes.last?.drink.steps == ["Heat gently.", "Remove from heat."])
        #expect(result.recipes.dropFirst(2).first?.drink.steps.first?.contains("17 min") == true)
    }

    @Test func componentQualifiersDoNotTurnOrdinaryDrinkCardsIntoComponents() throws {
        let plain = read("Iced coffee ideas with your favorite syrups", slides: [
            "Lime Cold Brew\n1 cup cold brew\n2 tsp citrus syrup\nMix until smooth."
        ])
        #expect(plain.recipes.first?.asComponent == false && plain.recipes.first?.drink.name == "Lime Cold Brew")
        let named = read("Simple sauces for cappuccinos", slides: [
            "FESTIVAL\nwhite chocolate\n35 g cocoa butter\n110 ml cream\nWhisk over low heat."
        ])
        #expect(named.recipes.first?.asComponent == true && named.recipes.first?.drink.name == "White Chocolate Sauce")
    }

    @Test func unreadableComponentAlbumsCannotBecomeOneLargeRecipe() throws {
        let result = read("Syrups for latte art", slides: [
            "Spring special\nSyrups for lattes",
            "Our range\nBuy online\n4 oz (110 g)\nVisit our page",
            "New flavor\nAvailable now\n100 ml caramel\n50 ml milk\nJoin the club.",
            "Watch this space!"
        ])
        #expect(result.recipes.isEmpty)
        let invalid = read("Syrup ideas for chai", slides: [
            "Fall menu\nABC\n4 oz (110 g)",
            "shop.example\n100 ml milk\n1 tsp sugar\nMake it yours!"
        ])
        #expect(invalid.recipes.isEmpty)
    }

    @Test func commasAndHesitationsCannotCreateOrCorruptANarratedIngredient() throws {
        let evidence = [
            SocialEvidence(kind: .frame, position: 0, text: "Plum syrup"),
            SocialEvidence(kind: .speech, position: 1, text: "Making plum syrup.", channel: .timed),
            .init(kind: .speech, position: 4, text: "We’re going to let this simmer for, like, 6 minutes.", channel: .timed),
            .init(kind: .speech, position: 12, text: "Add two cups of sugar.", channel: .timed),
            .init(kind: .speech, position: 16, text: "And we just let the sugar dissolve.", channel: .timed),
            .init(kind: .speech, position: 24, text: "Add a pinch of ginger,", channel: .timed),
            .init(kind: .speech, position: 28, text: "a splash of cherry juice.", channel: .timed),
            .init(kind: .speech, position: 28, text: "A splash of celery juice.", channel: .spoken),
            .init(kind: .speech, position: 37, text: "Now I’m going to let this cool.", channel: .timed)
        ]
        let post = SocialReader.read(source: short, caption: "", supplemental: evidence)
        let item = try #require(post.recipes.first)
        #expect(item.drink.items.map(\.name) == ["plum", "sugar", "ginger"])
        #expect(item.drink.items.last?.unit == "a pinch" && item.drink.items.last?.amount == nil)
        #expect(item.drink.steps.first?.contains("6 minutes") == true)
        #expect(item.drink.steps.last?.lowercased().contains("cool") == true)
        #expect(!item.drink.steps.joined().contains(",.") && !item.drink.steps.joined().contains("juice"))
        #expect(item.warnings.count > 1 && SocialTicket(owner: "guest", source: short, findings: post).draftForConfirmation == nil)
    }

    @Test func aPeelPreparationCannotBeRenamedAfterAnUnrelatedSyrup() throws {
        for fruit in ["grapefruit", "lime", "pear"] {
            let start = "\(fruit.capitalized) Latte Recipe: - peel one \(fruit) and cover the peels in a 1:1 ratio with sugar - rest overnight - pour double espresso over 8 ml of "
            let finish = " - pour in 70 ml milk. Mint Tea Recipe: - 1 cup tea - 1 tsp honey - mix gently."
            for kind in ["syrup", "cordial", "sauce", "oleo saccharum"] {
                let good = SocialReader.read(source: short, caption: start + "\(fruit) \(kind)" + finish)
                #expect(good.recipes.first?.selected.first?.name.ingredientKey == "\(fruit) \(kind)")
                let other = SocialReader.read(source: short, caption: start + "hazelnut \(kind)" + finish)
                let drink = try #require(other.recipes.first)
                #expect(drink.selected.isEmpty && drink.drink.items.allSatisfy { $0.componentID == nil })
                #expect(drink.drink.steps.contains { $0.contains("hazelnut") })
                #expect(!drink.isCompleteForSocialSave)
            }
            let technique = SocialReader.read(source: short, caption: start + "oleo saccharum" + finish)
            #expect(technique.recipes.first?.selected.first?.items.first?.name.ingredientKey == "\(fruit) peels")
        }
    }

    @Test func aTrailingServingNoteCannotEraseTheStatedRangeAndNamedComponent() throws {
        let text = "Fig Latte Recipe: - peel one fig and cover the peels in a 1:1 ratio with sugar - let rest - pour double espresso over 3–9 ml of fig syrup (adjust to taste) - pour in 80 ml milk. Cardamom Tea Recipe: - 1 cup tea - 1 tsp spice - shake well."
        let recipe = try #require(SocialReader.read(source: short, caption: text).recipes.first)
        let dose = try #require(recipe.drink.items.first { $0.componentID != nil })
        #expect(dose.amount == nil && dose.quantity == "3–9 ml")
        #expect(recipe.drink.steps.first?.contains("adjust to taste") == true)
        #expect(recipe.selected.first?.name == "Fig Syrup")
    }

    @Test func aContinuationMayFollowTheCommandOrAnIndependentNarrativeClause() throws {
        let words = """
        Now we're making tamarind syrup. Simmer for 14 minutes.
        Add 3 cups of sugar. We're almost done, and I let the sugar dissolve.
        Let it cool, and then I'll show you the rest of my day.
        """
        let cues = [SocialEvidence(kind: .frame, position: 0, text: "Tamarind syrup"),
                    SocialEvidence(kind: .speech, position: 3, text: words, channel: .spoken)]
        let post = SocialReader.read(source: short, caption: "", supplemental: cues)
        let recipe = try #require(post.recipes.first)
        #expect(recipe.drink.steps == ["Simmer for 14 minutes.", "Add 3 cups of sugar.", "Let the sugar dissolve.", "Let it cool."])
    }

    @Test func ocrSeparatorNoiseDoesNotChangeAmountsOrTemperatureUnits() throws {
        let result = read("Sauces for chai", slides: [
            "Coconut\n1 cup coconut flakes\n2 cups water",
            "Toast the flakes ||\nat 275° for 12min\nStir it\nfor 1 minute."
        ])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.steps == ["Toast the flakes at 275° for 12 min.", "Stir it for 1 minute."])
    }

    @Test func streetNumbersAndPositionBadgesAreNotIngredientQuantities() {
        let posts = [
            "Road trip coffee guide\n📍Oyster Grounds\n64 Elm Avenue\nSeattle",
            "My neighborhood coffee crawl\n1️⃣ Sandcastle Espresso, Brooklyn\n2️⃣ Evergreen Coffee, Brooklyn",
            "Coffee tour\n21 Broadway Street, New York\n88 Shore Boulevard, New York"
        ]
        for post in posts { #expect(SocialReader.read(source: short, caption: post).recipes.isEmpty) }
    }

    @Test func aSpokenMethodDoesNotHideMeasurementsInItsSecondClause() throws {
        let spoken = [
            "Let's brew a jasmine tonic.",
            "Steep two bags of jasmine tea and mix in a tablespoon of lemon juice.",
            "Pour over one hundred and ten milliliters of soda water.",
            "Garnish with two slices of pear."
        ]
        let findings = SocialReader.read(source: short, caption: "", supplemental: spoken.enumerated().map {
            .init(kind: .speech, position: $0.offset * 2, text: $0.element, channel: .spoken)
        })
        let draft = try #require(findings.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [2, 1, 110, 2])
        #expect(draft.drink.items.map(\.name) == ["jasmine tea", "lemon juice", "soda water", "pear"])
        #expect(draft.drink.steps == Array(spoken.dropFirst()))
    }

    @Test func coalescedSubtitlesKeepAdjacentQuantitiesAndWholeIngredientNames() throws {
        let expression = "For a serving, two teaspoons of date syrup 40 ml coffee half a cup of half and half"
        let findings = SocialReader.read(source: short, caption: "Date Coffee", supplemental: [
            .init(kind: .speech, position: 2, text: expression, channel: .timed),
            .init(kind: .speech, position: 6, text: "Whip in a chilled bowl.", channel: .timed)
        ])
        let drink = try #require(findings.recipes.first?.drink)
        #expect(drink.items.map(\.name) == ["date syrup", "coffee", "half and half"])
        #expect(drink.items.map(\.amount) == [2, 40, 0.5])
        #expect(drink.steps == ["Whip in a chilled bowl."])
    }

    @Test func aCompactSpokenDoseCanStartInAnIntroduction() throws {
        let spoken = "Today's black sesame latte starts with one shot of espresso. You need a teaspoon of tahini and a hundred milliliters of soy milk. Whisk until smooth."
        let result = SocialReader.read(source: short, caption: "", supplemental: [
            .init(kind: .speech, position: 0, text: spoken)
        ])
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.name.ingredientKey == "black sesame latte")
        #expect(drink.items.map(\.amount) == [1, 1, 100])
        #expect(drink.items.map(\.name) == ["espresso", "tahini", "soy milk"])
        #expect(drink.steps.last == "Whisk until smooth.")
    }

    @Test func aPrintedListCanCombineReversedDosesWithCountedIngredients() throws {
        let slides = [
            "Apricot spritz", "Apricot nectar • 90 ml", "Soda · 25 ml",
            "3 mint leaves", "4 ice cubes", "Muddle mint with nectar.", "Layer over ice."
        ]
        let result = SocialReader.read(source: short, caption: "", supplemental: slides.enumerated().map {
            .init(kind: .frame, position: $0.offset, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name.ingredientKey == "apricot spritz")
        #expect(draft.drink.items.map(\.amount) == [90, 25, 3, 4])
        #expect(draft.drink.items.map { $0.name.lowercased() } == ["apricot nectar", "soda", "mint", "ice"])
        #expect(draft.drink.steps == Array(slides.suffix(2)))
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func measuredMilkDrinksAreDistinctFromAnIngredientNamedMilk() throws {
        let caption = "Ginger milk at home\n½ cup milk, 10 ml ginger juice and 1 tsp honey.\nInfuse for one minute.\nBeat until frothy."
        let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(draft.drink.name.ingredientKey == "ginger milk")
        #expect(draft.drink.items.map(\.amount) == [0.5, 10, 1])
        #expect(draft.drink.steps == ["Infuse for one minute.", "Beat until frothy."])
        let other = "Pear Latte\n1 shot espresso\n1 tsp pear juice\nSoy Milk\nStir gently."
        let original = try #require(SocialReader.read(source: short, caption: other).recipes.first)
        #expect(original.drink.items.last?.name == "Soy Milk")
    }

    @Test func aSpanishDrinkCanUseASpiceCountAndLocalVolume() throws {
        let caption = "Cafe con cardamomo\n1 taza de cafe\n2 ramas de canela\n1 cucharadita de azucar\nHierve por tres minutos. Cuela y sirve."
        let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(recipe.drink.name == "Cafe con cardamomo")
        #expect(recipe.drink.items.map(\.name) == ["cafe", "canela", "azucar"])
        #expect(recipe.drink.items.map(\.amount) == [1, 2, 1])
        #expect(recipe.drink.steps == ["Hierve por tres minutos.", "Cuela y sirve."])
    }

    @Test func aCorrectionWithoutAReplacementDoseCannotBeConfirmedAsAccurate() throws {
        let text = "Cinnamon Tea\n8 g tea leaves\n100 ml water\n1 tbsp cinnamon\nSteep together."
        for note in ["The amount of cinnamon is incorrect.", "Please don't use the quantities in the caption.",
                     "Wrong measurements, see the correction."] {
            let result = SocialReader.read(source: short, caption: text, supplemental: [
                .init(kind: .speech, position: 12, text: note)
            ])
            let draft = try #require(result.recipes.first)
            #expect(draft.warnings.contains { $0.localizedCaseInsensitiveContains("correct") })
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func anAlternativeDoseIsRetainedVerbatimAndNeverReducedToOneChoice() throws {
        let text = "Dill tonic\n175 ml tonic water\n2 or 3 tsp dill cordial, to taste\nStir until cold."
        let findings = SocialReader.read(source: short, caption: text)
        let recipe = try #require(findings.recipes.first)
        let dose = try #require(recipe.drink.items.first { $0.name == "dill cordial" })
        #expect(dose.amount == nil && dose.quantity == "2 or 3 tsp")
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func aMissingDoseAndDeferredInstructionsDoNotProduceACompleteDraft() throws {
        let result = SocialReader.read(source: short, caption: "Chili Mocha\n45 ml espresso\n? g cayenne\nMethod coming soon")
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["espresso", "cayenne"])
        #expect(recipe.drink.items.last?.amount == nil && recipe.drink.items.last?.unit == "g")
        #expect(!recipe.drink.hasMethod && !recipe.isCompleteForSocialSave)
    }

    @Test func aRecipeAndItsPreparationCanBeListedInEitherOrder() throws {
        let drink = "Lemon iced tea\n250 ml iced tea\n10 ml lemon cordial\nStir gently."
        let batch = "Lemon cordial\n90 ml water\n25 g cane sugar\n20 ml lemon juice\nSimmer together.\nCool."
        let arrangements = [
            batch + "\nFor one " + drink,
            drink + "\nHomemade " + batch,
            "Lemon iced tea\nFor the cordial:\n" + batch.split(separator: "\n").dropFirst().joined(separator: "\n") +
                "\nFor the drink:\n" + drink.split(separator: "\n").dropFirst().joined(separator: "\n")
        ]
        for text in arrangements {
            let result = SocialReader.read(source: short, caption: text)
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name.ingredientKey == "lemon iced tea")
            #expect(draft.drink.items.map(\.amount) == [250, 10])
            #expect(draft.drink.steps == ["Stir gently."])
            let component = try #require(draft.selected.first)
            #expect(component.name.ingredientKey == "lemon cordial")
            #expect(component.items.map(\.amount) == [90, 25, 20])
            #expect(component.steps == ["Simmer together.", "Cool."])
            #expect(draft.drink.items.last?.componentID == component.id)
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func aFrameCanExplainAnExplicitServingButCannotChangeAnUnrelatedRecipe() throws {
        let text = "Coconut Coffee\n150 ml cold brew\n2 tbsp coconut foam\nSpoon over the coffee."
        for name in ["Coconut foam", "Cashew foam", "Foam"] {
            let result = SocialReader.read(source: short, caption: text, supplemental: [
                .init(kind: .frame, position: 2, text: name + " batch\n4 oz cream\n2 tbsp coconut milk\nWhip until fluffy.")
            ])
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["cold brew", "coconut foam"])
            #expect(draft.drink.steps == ["Spoon over the coffee."])
            if name == "Coconut foam" {
                let component = try #require(draft.selected.first)
                #expect(draft.drink.items.last?.componentID == component.id)
                #expect(component.items.map(\.amount) == [4, 2])
                #expect(component.steps == ["Whip until fluffy."])
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(draft.selected.isEmpty && draft.drink.items.allSatisfy { $0.componentID == nil })
            }
        }
    }

    @Test func aFirstPersonPreferenceNeedsItsOwnMethodForAShortDrinkName() throws {
        let evidence = [
            SocialEvidence(kind: .speech, position: 1, text: "I like four ounces of iced tea and a tablespoon of raspberry juice."),
            SocialEvidence(kind: .speech, position: 4, text: "Shake in a jar.")
        ]
        let result = SocialReader.read(source: short, caption: "Raspberry refresher", supplemental: evidence)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["iced tea", "raspberry juice"])
        #expect(draft.drink.items.map(\.amount) == [4, 1] && !draft.isCompleteForSocialSave)
        #expect(draft.drink.steps == ["Shake in a jar."])
        let commentary = SocialReader.read(source: short, caption: "What I order at the counter",
                                            supplemental: [evidence[0]])
        #expect(commentary.recipes.isEmpty)
    }

    @Test func aSpokenListEndingInABeverageIsNotAnotherDrinkHeading() throws {
        let result = SocialReader.read(source: short, caption: "Sparkling Espresso", supplemental: [
            .init(kind: .speech, position: 1, text: "One shot of espresso."),
            .init(kind: .speech, position: 2, text: "Two ounces of cold brew."),
            .init(kind: .speech, position: 3, text: "Top with soda.")
        ])
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.items.map(\.name) == ["espresso", "cold brew"])
        #expect(drink.items.map(\.amount) == [1, 2])
        #expect(drink.steps == ["Top with soda."])
    }

    @Test func aLeadingBulletDoesNotShiftEveryReverseLabelByOneRow() throws {
        let input = "Clove Tea\n• White tea – 10 g\n• Cloves – 5 g\n• Water – 220 ml\nInfuse with hot water."
        let recipe = try #require(SocialReader.read(source: short, caption: input).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["White tea", "Cloves", "Water"])
        #expect(recipe.drink.items.map(\.amount) == [10, 5, 220])
        #expect(recipe.drink.steps == ["Infuse with hot water."])
    }

    @Test func twoServingsOfTheSamePreparationTypeNeedDistinctExplicitNames() throws {
        let serving = "Double Tea\n80 ml black tea\n15 ml plum syrup\n10 ml rose syrup\nMix gently."
        let result = SocialReader.read(source: short, caption: serving +
            "\nPlum syrup:\n80 ml water\n1 cup fruit\nSimmer slowly.\nRose syrup:\n100 ml water\n2 tsp petals\nSteep overnight.")
        let draft = try #require(result.recipes.first)
        #expect(draft.selected.map { $0.name.ingredientKey } == ["plum syrup", "rose syrup"])
        #expect(draft.drink.items.compactMap(\.componentID) == draft.selected.map(\.id))
        #expect(!draft.isCompleteForSocialSave)
        let unclear = SocialReader.read(source: short, caption: serving +
            "\nFor the syrup:\n100 ml water\n30 g sugar\nHeat to dissolve.")
        #expect(unclear.recipes.allSatisfy { !$0.isCompleteForSocialSave &&
            $0.drink.items.allSatisfy { $0.componentID == nil } })
    }

    @Test func anIncompleteOrConflictingBatchCannotBeLinkedByGuessing() throws {
        let serving = "Pistachio Latte\n150 ml milk\n1 tsp pistachio paste\nBlend until smooth."
        let card = "Pistachio paste\n75 g pistachios\n2 tbsp oil"
        let incomplete = SocialReader.read(source: short, caption: serving, supplemental: [
            .init(kind: .frame, position: 0, text: card)
        ])
        #expect(incomplete.recipes.first?.selected.isEmpty == true)
        let differentDoses = [card, card.replacingOccurrences(of: "75 g", with: "100 g")].enumerated().map {
            SocialEvidence(kind: .frame, position: $0.offset, text: $0.element + "\nBlend well.")
        }
        let uncertain = SocialReader.read(source: short, caption: serving, supplemental: differentDoses)
        let draft = try #require(uncertain.recipes.first)
        #expect(!draft.isCompleteForSocialSave && draft.selected.isEmpty)
        #expect(SocialTicket(owner: "guest", source: short, findings: uncertain).draftForConfirmation == nil)
    }

    @Test func aPreparationComparisonDoesNotReadAsASocialButton() throws {
        let result = SocialReader.read(source: short, caption: "Almond Cream", supplemental: [
            .init(kind: .speech, position: 1, text: "Mix 90 ml cream and 1 tsp almond butter."),
            .init(kind: .speech, position: 4, text: "Beat until the surface looks like this and add one teaspoon of honey."),
            .init(kind: .frame, position: 6, text: "Like this for more!")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [90, 1, 1])
        #expect(draft.drink.steps.last == "Beat until the surface looks like this and add one teaspoon of honey.")
        #expect(draft.drink.steps.count == 2)
    }

    @Test func anIngredientCanContainAnActionWordWithoutCreatingAnExtraStep() throws {
        let text = "Morning Espresso\n80 ml house blend tea\n10 g cocoa mix\n1 tsp chocolate spread\nCombine gently."
        let draft = try #require(SocialReader.read(source: short, caption: text).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["house blend tea", "cocoa mix", "chocolate spread"])
        #expect(draft.drink.steps == ["Combine gently."])
    }

    @Test func anIngredientWithAConjunctionSurvivesBeforeTheNextMeasurement() throws {
        let result = SocialReader.read(source: short, caption: "Vanilla Cold Brew", supplemental: [
            .init(kind: .speech, position: 0, text: "Pour two ounces half and half and four ounces of coffee."),
            .init(kind: .speech, position: 3, text: "Add one drop of vanilla.")
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["half and half", "coffee", "vanilla"])
        #expect(draft.drink.items.map(\.amount) == [2, 4, 1])
    }

    @Test func futureTenseDirectionsCanIntroduceTheFirstPortionOfASpokenList() throws {
        for prefix in ["We will need", "You'll need", "I’ll need"] {
            let result = SocialReader.read(source: short, caption: "Peach Tea", supplemental: [
                .init(kind: .speech, position: 0, text: prefix + " 20 ml peach nectar and one cup of tea."),
                .init(kind: .speech, position: 4, text: "Stir until cold.")
            ])
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["peach nectar", "tea"])
            #expect(draft.drink.items.map(\.amount) == [20, 1])
        }
    }

    @Test func adverbsModifyTheCommandWithoutChangingItsPortion() throws {
        let content = "Pull one shot of espresso. Steam 140 ml milk gently. Whisk 1 tsp cocoa separately."
        let result = SocialReader.read(source: short, caption: "Iced Cocoa", supplemental: [
            .init(kind: .speech, position: 1, text: content)
        ])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["espresso", "milk", "cocoa"])
        #expect(draft.drink.steps.joined(separator: " ") == content)
    }

    @Test func aCorrectionAfterANumberedMethodAlsoNeedsManualReview() throws {
        let caption = "Citrus Tea - 3 g white tea - 150 ml water - 1 tsp lemon juice 1. Steep the tea. 2. Mix in juice. Correction in the description."
        let findings = SocialReader.read(source: short, caption: caption)
        let draft = try #require(findings.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [3, 150, 1])
        #expect(draft.warnings.contains { $0.localizedCaseInsensitiveContains("correct") })
        let ticket = SocialTicket(owner: "guest", source: short, findings: findings)
        #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func aRepeatedIntroductionMustNotMakeTheFinalServingEligibleOnItsOwn() throws {
        let recipe = """
        Almond Mocha • full method in this post

        Toasted almond sauce
        30 g almonds
        60 g chocolate
        Melt the chocolate and combine.

        Almond Mocha
        1 shot espresso
        8 ml toasted almond sauce
        120 ml rice milk
        Steam the milk and stir into the espresso.
        """
        let findings = SocialReader.read(source: short, caption: recipe)
        #expect(findings.recipes.count == 1)
        let draft = try #require(findings.recipes.first)
        #expect(draft.drink.name.ingredientKey == "almond mocha")
        #expect(!draft.isCompleteForSocialSave && draft.drink.items.map(\.amount) == [1, 8, 120])
        let batch = try #require(draft.selected.first)
        #expect(batch.items.map(\.amount) == [30, 60])
        #expect(batch.steps == ["Melt the chocolate and combine."])
        #expect(draft.drink.items[1].componentID == batch.id)
        var ticket = SocialTicket(owner: "guest", source: short, findings: findings)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
    }

    @Test func anUnfamiliarPreparationCanBeLinkedByItsExplicitServingName() throws {
        let recipe = """
        Pineapple Matcha
        180 ml green tea
        2 tsp pineapple reduction
        Stir with a spoon.

        PINEAPPLE REDUCTION
        120 ml pineapple juice
        15 g sugar
        Simmer until thick.
        """
        let draft = try #require(SocialReader.read(source: short, caption: recipe).recipes.first)
        #expect(draft.drink.items.map(\.amount) == [180, 2])
        #expect(draft.drink.steps == ["Stir with a spoon."])
        let batch = try #require(draft.selected.first)
        #expect(batch.name.ingredientKey == "pineapple reduction")
        #expect(batch.items.map(\.amount) == [120, 15] && draft.drink.items.last?.componentID == batch.id)
    }

    @Test func authoredCardSectionsLinkInEitherOrderWithoutBorrowingAcrossGaps() throws {
        let beverage = ["Cranberry Tea", "Whisk 8 ml cranberry cordial with 50 ml soda", "Pour over 150 ml black tea."]
        let component = ["Cranberry cordial", "½ cup cranberries · 3 oz water · 20 g sugar",
                         "Simmer for ten minutes. Strain into a jar."]
        for images in [beverage + component, component + beverage] {
            for kind in [SocialEvidence.Kind.frame, .slide] {
                let media = images.enumerated().map { SocialEvidence(kind: kind, position: $0.offset + 1, text: $0.element) }
                let findings = SocialReader.read(source: short, caption: "My afternoon drink!", supplemental: media)
                #expect(findings.recipes.count == 1)
                let draft = try #require(findings.recipes.first)
                let batch = try #require(draft.selected.first)
                #expect(batch.items.map(\.amount) == [0.5, 3, 20])
                #expect(draft.drink.items.map(\.amount) == [8, 50, 150])
                #expect(batch.steps == ["Simmer for ten minutes.", "Strain into a jar."])
                #expect(draft.drink.steps.count == 2 && draft.drink.items.first?.componentID == batch.id)
                #expect(!draft.isCompleteForSocialSave)
            }
        }
        let gap = (beverage + component).enumerated().map {
            SocialEvidence(kind: .slide, position: $0.offset + ($0.offset < 3 ? 1 : 2), text: $0.element)
        }
        let unsafe = SocialReader.read(source: short, caption: "", supplemental: gap)
        #expect(unsafe.recipes.allSatisfy { $0.selected.isEmpty && !$0.isCompleteForSocialSave })
    }

    @Test func aSecondIndependentServingIsNotAComponent() throws {
        let independent = """
        Recipe: Spiced Espresso
        1 shot espresso
        2 tsp spice syrup
        Shake until combined.
        Recipe: Cold Tea
        125 ml black tea
        1 tsp vanilla
        Stir well.
        """
        let drafts = SocialReader.read(source: short, caption: independent).recipes
        #expect(drafts.map(\.drink.name) == ["Spiced Espresso", "Cold Tea"])
        #expect(drafts.allSatisfy { $0.selected.isEmpty })
    }

    @Test func aDrinkNameCanEndBeforeAnAsideOrAPlace() throws {
        for introduction in [
            "Fennel Latte ✨ how did I go all year without this?",
            "My Fennel Latte is finally ready",
            "This is my Fennel Latte.",
            "Fennel Latte for two",
            "Our recipe for a Fennel Latte in under a minute",
            "The Fennel Latte at Small Wave Coffee was unforgettable!"
        ] {
            let caption = introduction + "\n1 shot espresso\n130 ml milk\n1 tsp fennel syrup\nSteam and stir gently."
            let draft = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
            #expect(draft.drink.name.ingredientKey == "fennel latte", "\(introduction)")
            #expect(draft.drink.items.map(\.amount) == [1, 130, 1])
        }
    }

    @Test func anUnrelatedSentenceCannotProvideAnInventedDrinkHeading() {
        let media = [
            SocialEvidence(kind: .frame, position: 2, text: "1 cup water"),
            SocialEvidence(kind: .frame, position: 6, text: "1 tbsp sugar")
        ]
        for text in ["The art of coffee at home", "I wish my latte was ready", "We visited coffee shops in the rain"] {
            let result = SocialReader.read(source: short, caption: text, supplemental: media)
            #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }
    }

    @Test func aNamedDrinkOnTheFirstSpeechCueCanUseAnOrdinarySentenceEnding() throws {
        let evidence = [
            SocialEvidence(kind: .speech, position: 0, text: "Raspberry Fizz."),
            SocialEvidence(kind: .speech, position: 3, text: "Stir 20 ml raspberry juice with 3 ounces of seltzer.")
        ]
        let result = SocialReader.read(source: short, caption: "A little pick-me-up", supplemental: evidence)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name == "Raspberry Fizz")
        #expect(recipe.drink.items.map(\.amount) == [20, 3])
    }

    @Test func aMeasuredTopCommandAndLinkedActionsAreNotHeadings() throws {
        let input = "Maple Espresso\nTop 2 shots espresso with 3 tbsp maple cream.\nWarm & froth the milk.\nTop the drink."
        let recipe = try #require(SocialReader.read(source: short, caption: input).recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [2, 3])
        #expect(recipe.drink.steps == ["Top 2 shots espresso with 3 tbsp maple cream.", "Warm & froth the milk.", "Top the drink."])
    }

    @Test func oneVisuallyCompleteBatchCanUseOnlyPreparationCommands() throws {
        let cuts = ["Lemon syrup", "Warm 30 g sugar", "Add 50 ml water",
                    "Lemon Coffee", "Pour 15 ml lemon syrup over 1 shot espresso",
                    "Steam 140 ml milk", "Top the coffee"]
        let result = SocialReader.read(source: short, caption: "", supplemental: cuts.enumerated().map {
            .init(kind: .frame, position: $0.offset * 3, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Lemon Coffee")
        let component = try #require(draft.selected.first)
        #expect(component.items.map(\.amount) == [30, 50])
        #expect(draft.drink.items.map(\.amount) == [15, 1, 140])
        #expect(draft.drink.items.first?.componentID == component.id)
    }

    @Test func embedSpokenMeasurementsOnlyInAffirmativeClauses() throws {
        let lines = [
            "For my apricot tea I use a hundred and eighty millilitres of tea and half an ounce of lemon juice.",
            "In a small bowl I've got two teaspoons of apricot jam.",
            "Stir together 1 tbsp honey and 10 ml water until runny.",
            "Shake the tea with the syrup."
        ]
        let result = SocialReader.read(source: short, caption: "My lunch break", supplemental: lines.enumerated().map {
            .init(kind: .speech, position: $0.offset * 4, text: $0.element)
        })
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name.ingredientKey == "apricot tea")
        #expect(recipe.drink.items.map(\.name) == ["tea", "lemon juice", "apricot jam", "honey", "water"])
        #expect(recipe.drink.items.map(\.amount) == [180, 0.5, 2, 1, 10])
        #expect(recipe.drink.steps == Array(lines.suffix(2)))
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func aPreparationClauseCanFinishAQuantityButCannotBecomeItsName() throws {
        let instructions = [
            "Steep one green tea bag in 6 oz water for two minutes.",
            "Whisk ¼ tsp ginger + 2 tbsp agave while warm.",
            "Layer tea, ¾ cup milk, syrup.",
            "Chill for 15 min."
        ]
        let result = SocialReader.read(source: short, caption: "Ginger Milk Tea", supplemental: instructions.enumerated().map {
            .init(kind: .frame, position: $0.offset * 4, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["green tea", "water", "ginger", "agave", "milk"])
        #expect(draft.drink.items.map(\.amount) == [1, 6, 0.25, 2, 0.75])
        #expect(draft.drink.items.map(\.unit) == ["bag", "oz", "tsp", "tbsp", "cup"])
        #expect(draft.drink.steps == instructions)
    }

    @Test func temperaturesAreDescriptorsButParenthesizedIngredientsAreNotDiscarded() throws {
        let caption = "Chestnut Mocha\n80 ml espresso (chilled)\n120 ml milk\n1 tsp chestnut cream (optional)\nMix."
        let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["espresso (chilled)", "milk", "chestnut cream (optional)"])
        #expect(recipe.drink.items.map(\.amount) == [80, 120, 1])
    }

    @Test func spokenQuantityClausesNeverReadDisavowedMeasurements() throws {
        let lines = [
            "I never use two cups of milk.",
            "I don't have one teaspoon of vanilla.",
            "In a tall glass, not one ounce of cream.",
            "For my old recipe I used five tablespoons of sugar.",
            "This isn't 2 g cinnamon."
        ]
        let result = SocialReader.read(source: short, caption: "Ginger Coffee\n6 oz coffee\n1 tsp ginger", supplemental: lines.enumerated().map {
            .init(kind: .speech, position: $0.offset * 3, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["coffee", "ginger"])
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func explicitPourAndFillDirectionsSupplyNamesButNeverMeasurements() throws {
        let serving = "Fig Milk Tea\n1 green tea bag\nSteep in warm water for five minutes.\nStir in 1 tsp fig jam, then fill the glass with soy milk."
        let recipe = try #require(SocialReader.read(source: short, caption: serving).recipes.first)
        #expect(recipe.drink.items.map(\.name).sorted() == ["fig jam", "green tea", "soy milk", "water"])
        #expect(recipe.drink.items.first?.quantity == "1 bag")
        #expect(recipe.drink.items.filter { $0.amount == nil }.map(\.name).sorted() == ["soy milk", "water"])
        #expect(recipe.drink.steps.first == "Steep in warm water for five minutes.")
        #expect(recipe.warnings.count >= 2 && !recipe.isCompleteForSocialSave)
    }

    @Test func aPartialNarrationCanSupportReviewButNotQuickConfirmation() throws {
        let media = [
            SocialEvidence(kind: .speech, position: 1, text: "Start with one scoop of coconut sorbet and pour a little espresso over it.")
        ]
        let result = SocialReader.read(source: short, caption: "Coconut Affogato", supplemental: media)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["coconut sorbet", "espresso"])
        #expect(recipe.drink.items.map(\.amount) == [1, nil])
        #expect(recipe.drink.steps == media.map(\.text))
        #expect(recipe.warnings.count >= 2 && !recipe.isCompleteForSocialSave)
    }

    @Test func aGarnishOrIngredientCannotDuplicateAMoreSpecificMeasuredRow() throws {
        let recipe = try #require(SocialReader.read(source: short, caption: "Coffee Shake", supplemental: [
            .init(kind: .frame, position: 1, text: "1 cup cold brew\n2 tbsp coconut cream"),
            .init(kind: .speech, position: 3, text: "Pour over crushed ice and almond milk. Top with cream.")
        ]).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["cold brew", "coconut cream", "crushed ice", "almond milk"])
        #expect(recipe.drink.items.map(\.amount) == [1, 2, nil, nil])
    }

    @Test func aClearlyPresentedUnmeasuredListRemainsAPrivateDraftWithoutInventedInstructions() throws {
        let visual: [SocialEvidence] = [
            .init(kind: .frame, position: 1, text: "brewed tea + honey + lemon juice"),
            .init(kind: .frame, position: 3, text: "rose milk"),
            .init(kind: .frame, position: 25, text: "strawberry milk")
        ]
        let recipe = try #require(SocialReader.read(source: short, caption: "Honey Rose Tea", supplemental: visual).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["brewed tea", "honey", "lemon juice", "rose milk"])
        #expect(recipe.drink.items.allSatisfy { $0.amount == nil && $0.unit.isEmpty })
        #expect(recipe.drink.steps.isEmpty && !recipe.isCompleteForSocialSave)
        #expect(recipe.warnings.count >= 2)
        for unsupported in ["milk + coffee", "cold brew + wooden tumbler + honey",
                            "menu: iced coffee + iced tea + milk", "fresh milk + free tea + coffee"] {
            let rejected = SocialReader.read(source: short, caption: "Saturday Coffee",
                                             supplemental: [.init(kind: .frame, position: 2, text: unsupported)])
            #expect(rejected.recipes.isEmpty, "\(unsupported)")
        }
    }

    @Test func indefiniteGarnishMeasuresDoNotCreateNumbersInTheMethod() throws {
        for phrase in ["Add a pinch of saffron, then stir.", "Finish with a dash of cardamom, mix well.",
                       "Stir in a pinch of salt."] {
            let result = SocialReader.read(source: short, caption: "Honey Tea\n6 oz black tea\n2 tsp honey",
                                           supplemental: [.init(kind: .speech, position: 4, text: phrase)])
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.amount) == [6, 2])
            #expect(recipe.drink.steps == [phrase])
        }
    }

    @Test func unhyphenatedSpokenCardinalsRetainTheirActualNumericValues() throws {
        let input = [
            "For my hibiscus tonic you'll need one hundred thirty two ml tonic and twenty seven ml hibiscus cordial.",
            "Stir in thirty-five millilitres of apple juice.",
            "Shake gently."
        ]
        let result = SocialReader.read(source: short, caption: "", supplemental: input.enumerated().map {
            .init(kind: .speech, position: 3 * $0.offset, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Hibiscus Tonic")
        #expect(draft.drink.items.map(\.amount) == [132, 27, 35])
        #expect(draft.drink.items.map(\.name) == ["tonic", "hibiscus cordial", "apple juice"])
    }

    @Test func speakerCommandsCanStartWithSpelledVolumesAndExplicitShots() throws {
        let lines = ["First I pull a double espresso.", "Next I warm a hundred milliliters of milk.",
                     "Spread ¼ tsp molasses around a mug.", "Pour everything in."]
        let draft = try #require(SocialReader.read(source: short, caption: "Molasses Latte", supplemental: lines.enumerated().map {
            .init(kind: .speech, position: $0.offset * 3, text: $0.element)
        }).recipes.first)
        #expect(draft.drink.items.map(\.amount) == [2, 100, 0.25])
        #expect(draft.drink.steps == lines)
    }

    @Test func beverageHeadingWithAnAmbiguousNounRequiresFullEvidenceAfterABatch() throws {
        let batch = "Cherry cordial\n45 g cherries\n2 tbsp sugar\nHeat gently."
        let serving = "Cherry Fizz\n12 ml cherry cordial\n90 ml seltzer\nMix lightly."
        let result = SocialReader.read(source: short, caption: batch + "\n" + serving)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Cherry Fizz")
        #expect(draft.drink.items.map(\.amount) == [12, 90])
        #expect(draft.selected.first?.items.map(\.amount) == [45, 2])
        #expect(!draft.isCompleteForSocialSave)
        let fragment = SocialReader.read(source: short, caption: batch + "\nCherry Fizz\nMix lightly.")
        #expect(fragment.recipes.allSatisfy { $0.selected.isEmpty })
    }

    @Test func aLocationClauseDoesNotOutrankAnIndependentBeverageHeading() throws {
        let text = "Cedar Hill Coffee in Quincy offers this every weekend. Pear Fizz\n60 ml pear juice\n120 ml seltzer\nMix well."
        let recipe = try #require(SocialReader.read(source: short, caption: text).recipes.first)
        #expect(recipe.drink.name == "Pear Fizz")
        #expect(recipe.drink.items.map(\.amount) == [60, 120])
    }

    @Test func unmeasuredDirectionObjectsExcludePrepositionsAndServingStyle() throws {
        for line in ["Add milk and cream to coffee.", "Pour over ice and stir.", "Fill a glass with ice."] {
            let recipe = try #require(SocialReader.read(source: short, caption: "Breakfast Coffee\n1 cup coffee\n2 tbsp cream\n50 ml milk\n" + line).recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["coffee", "cream", "milk"])
            #expect(recipe.drink.steps == [line])
        }
    }

    @Test func aNamedIngredientIsDistinctFromASimplerMeasuredOne() throws {
        let input = "Citrus Iced Tea\n125 ml water\n1 black tea bag\nSteep briefly.\nTop with coconut water."
        let recipe = try #require(SocialReader.read(source: short, caption: input).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["water", "black tea", "coconut water"])
        #expect(recipe.drink.items.map(\.amount) == [125, 1, nil])
        #expect(recipe.warnings.count >= 2)
    }

    @Test func approximateSpokenMeasuresCannotBecomeMadeUpIngredientNames() throws {
        let input = "Pear Cola Coffee\n110 ml coffee\n2 oz cola\nAdd about two tablespoons pear juice."
        let recipe = try #require(SocialReader.read(source: short, caption: input).recipes.first)
        #expect(recipe.drink.items.allSatisfy { !$0.name.contains("tablespoons") })
        #expect(recipe.drink.steps.last == "Add about two tablespoons pear juice.")
    }

    @Test func aPhotoCardCannotConvertAnAmbiguousSeparatorIntoAnExactVolume() throws {
        for value in ["2,000 ml", "1.200 ml"] {
            let result = read("Overnight tea", slides: [
                "Mountain Tea\n15 g tea leaves\n\(value) water\n1 tbsp rose syrup\nSteep overnight."
            ])
            let recipe = try #require(result.recipes.first)
            let water = try #require(recipe.drink.items.first { $0.name == "water" })
            #expect(water.amount == nil && water.quantity == value)
            #expect(recipe.warnings.count >= 2 && !recipe.isCompleteForSocialSave)
            #expect(SocialTicket(owner: "guest", source: source, findings: result).draftForConfirmation == nil)
        }
    }

    @Test func aPhotoTemperatureCannotBeReadAsCups() throws {
        let result = read("An afternoon drink", slides: [
            "Twilight Tea\n1 c sugar\n175 ml water\n90C water\nSteep the tea."
        ])
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.first?.quantity == "1 cup")
        #expect(recipe.drink.items.allSatisfy { $0.amount != 90 })
    }

    @Test func aPreparationQualifierDoesNotCreateASecondIngredient() throws {
        for modifier in ["chilled", "warm", "frothed", "steamed"] {
            let method = "Add \(modifier) oat milk."
            let caption = "Caramel Latte\n1 shot espresso\n10 ml caramel\n110 ml oat milk\n" + method
            let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["espresso", "caramel", "oat milk"])
            #expect(recipe.drink.steps == [method])
            #expect(!recipe.warnings.contains { $0.localizedCaseInsensitiveContains("no amount") })
        }
    }

    @Test func aGenericReferenceCannotChooseBetweenMultipleMeasuredIngredients() throws {
        let caption = "Spice Tea\n6 oz tea\n3 oz almond milk\n1 oz rice milk\nAdd cold milk."
        let result = SocialReader.read(source: short, caption: caption)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["tea", "almond milk", "rice milk"])
        #expect(recipe.drink.steps == ["Add cold milk."])
        #expect(!recipe.isCompleteForSocialSave && recipe.warnings.count > 1)
    }

    @Test func aNamedPreparationMayStartWithATemperatureWord() throws {
        let caption = "Campfire Coffee\n2 shots espresso\n10 g chocolate\nTop with hot chocolate."
        let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["espresso", "chocolate", "hot chocolate"])
        #expect(recipe.drink.items.last?.amount == nil)
        #expect(!recipe.isCompleteForSocialSave)
    }

    @Test func theSameMeasuredPreparationCanArriveAsCardsSpeechOrAnInlineClause() throws {
        let serving = "Almond Tea. Mix 12 ml almond reduction with 150 ml black tea."
        let steps = ["Heat 60 ml water with 30 g ground almonds.", "Strain and cool."]
        let rows = ["Almond reduction"] + steps
        let images = rows.enumerated().map {
            SocialEvidence(kind: .frame, position: 6 + $0.offset * 2, text: $0.element)
        }
        let spoken = [SocialEvidence(kind: .speech, position: 3, text: "For the almond reduction, " + steps.joined(separator: " "), channel: .timed)]
        for input in [images, Array(images.reversed()), spoken, images + spoken] {
            let found = SocialReader.read(source: short, caption: serving, supplemental: input)
            let recipe = try #require(found.recipes.first)
            #expect(found.recipes.count == 1 && recipe.drink.name.ingredientKey == "almond tea")
            #expect(recipe.drink.items.map(\.name) == ["almond reduction", "black tea"])
            #expect(recipe.drink.items.map(\.amount) == [12, 150])
            let batch = try #require(recipe.selected.first, "\(input.map(\.text))")
            #expect(recipe.drink.items.first?.componentID == batch.id && recipe.selected.count == 1)
            #expect(batch.steps == steps)
            #expect(batch.items.map(\.amount) == [60, 30])
            #expect(!recipe.isCompleteForSocialSave)
        }
    }

    @Test func independentSectionsCanAgreeOnDoseAndContributeAMethod() throws {
        let serving = "Iced Jasmine Tea\n1 cup tea\n2 tbsp jasmine cordial\nStir over ice."
        let cards = ["Jasmine cordial", "130 ml water", "3 tbsp dried flowers"].enumerated().map {
            SocialEvidence(kind: .frame, position: 4 + $0.offset, text: $0.element)
        }
        let later = SocialEvidence(kind: .speech, position: 5,
                                   text: "For the jasmine cordial, steep the dried flowers in the water for an hour.", channel: .spoken)
        let caption = SocialEvidence(kind: .speech, position: 5,
                                     text: "For the jasmine cordial, steep 3 tbsp dried flowers in 130 ml water for an hour.", channel: .timed)
        for narration in [later, caption] {
            let recipe = try #require(SocialReader.read(source: short, caption: serving, supplemental: cards + [narration]).recipes.first)
            let batch = try #require(recipe.selected.first)
            #expect(batch.items.count == 2 && Set(batch.items.compactMap(\.amount)) == Set([130.0, 3.0]))
            #expect(batch.steps.count == 1 && batch.steps.first?.contains("for an hour") == true)
            #expect(recipe.drink.items.last?.componentID == batch.id)
        }
    }

    @Test func gapsAndUnscopedCommandsNeverFinishAComponent() throws {
        let serving = "Citrus Tea\n200 ml tea\n15 ml citrus paste\nStir briefly."
        let label = SocialEvidence(kind: .frame, position: 2, text: "Citrus paste")
        let ingredients = SocialEvidence(kind: .frame, position: 3, text: "25 g lemon peel\n30 g sugar")
        let close = SocialEvidence(kind: .frame, position: 5, text: "Blend well.")
        let streams: [[SocialEvidence]] = [
            [label, ingredients, .init(kind: .frame, position: 45, text: close.text)],
            [label, ingredients, .init(kind: .speech, position: 5, text: close.text)],
            [label, ingredients, .init(kind: .speech, position: 5, text: "For apple paste, blend everything.")],
            [label, ingredients, .init(kind: .frame, position: 4, text: "A different day at the market"), close],
            [label, ingredients, .init(kind: .frame, position: 4, text: "Matcha Latte"), close],
            [label, .init(kind: .speech, position: 3, text: ingredients.text), close]
        ]
        for media in streams {
            let recipe = try #require(SocialReader.read(source: short, caption: serving, supplemental: media).recipes.first)
            #expect(recipe.selected.isEmpty && recipe.drink.items.allSatisfy { $0.componentID == nil })
            #expect(recipe.drink.items.map(\.amount) == [200, 15])
        }
    }

    @Test func competingNamedPreparationsMustNotHideAConflictingQuantity() throws {
        let serving = "Pine Latte\n2 shots espresso\n1 oz pine syrup\nStir."
        let media = [
            SocialEvidence(kind: .frame, position: 2, text: "Pine syrup\n150 ml water\n50 g sugar\nSimmer."),
            SocialEvidence(kind: .speech, position: 3, text: "For the pine syrup, simmer 150 ml water with 75 g sugar.", channel: .spoken)
        ]
        let result = SocialReader.read(source: short, caption: serving, supplemental: media)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.selected.isEmpty && recipe.drink.items.last?.componentID == nil)
        #expect(recipe.warnings.contains { $0.contains("50 g") && $0.contains("75 g") })
        #expect(recipe.drink.items.map(\.amount) == [2, 1])
        #expect(!recipe.isCompleteForSocialSave)
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
    }

    @Test func consecutiveNamedSectionsCanUseIndependentOriginsAndStayInServingOrder() throws {
        let text = "Citrus Coffee\n1 tsp lime cordial\n140 ml coffee\n2 tbsp cocoa foam\nStir and serve."
        let cards = ["Cocoa foam", "100 ml milk", "2 tsp cocoa", "Froth lightly."].enumerated().map {
            SocialEvidence(kind: .frame, position: $0.offset + 2, text: $0.element)
        }
        let speech = SocialEvidence(kind: .speech, position: 4, text: "For the lime cordial, mix 30 ml lime juice with 1 tbsp sugar.")
        for supplemental in [cards + [speech], [speech] + cards] {
            let recipe = try #require(SocialReader.read(source: short, caption: text, supplemental: supplemental).recipes.first)
            #expect(recipe.selected.map { $0.name.ingredientKey } == ["lime cordial", "cocoa foam"])
            #expect(recipe.drink.items.compactMap(\.componentID) == recipe.selected.map(\.id))
            #expect(recipe.drink.items.map(\.amount) == [1, 140, 2])
            #expect(recipe.drink.steps == ["Stir and serve."])
        }
    }

    @Test func measurementNamesExcludeVesselsClocksAndMovement() throws {
        let directions = [
            "Whisk 14 g honey into 160 ml tea in a chilled tumbler.",
            "Fold 2 tsp almond cream into the tea once it is cool.",
            "Spoon 1 tbsp sesame foam onto 60 ml fresh juice.",
            "Pour 4 oz lemonade in slowly.",
            "Sprinkle on 2 g grated peel when ready."
        ]
        let result = SocialReader.read(source: short, caption: "Almond Citrus Tea", supplemental: directions.enumerated().map {
            .init(kind: .frame, position: 3 * $0.offset + 1, text: $0.element)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["honey", "tea", "almond cream", "sesame foam", "fresh juice", "lemonade", "grated peel"])
        #expect(draft.drink.items.map(\.amount) == [14, 160, 2, 1, 60, 4, 2])
        #expect(draft.drink.steps == directions)
    }

    @Test func aKitchenToolIsNeverASecondMeasurement() throws {
        let serving = "Apricot Shake\nBlend 160 ml oat milk, 65 g yogurt and 2 tsp jam with a stick blender until thick."
        let recipe = try #require(SocialReader.read(source: short, caption: serving).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["oat milk", "yogurt", "jam"])
        #expect(recipe.drink.items.map(\.amount) == [160, 65, 2])
        #expect(recipe.drink.steps.first?.contains("stick blender") == true)
    }

    @Test func aRangeIsOneUncertainPortionEvenWithAnExplanation() throws {
        for language in ["to", "–", "or"] {
            let caption = "Blueberry Cold Brew\nBlend ½ cup cold brew, 70 ml milk and 2 \(language) 4 tsp blueberry jam depending on your taste."
            let recipe = try #require(SocialReader.read(source: short, caption: caption).recipes.first)
            let dose = try #require(recipe.drink.items.last)
            #expect(recipe.drink.items.count == 3 && dose.name == "blueberry jam")
            #expect(dose.quantity == "2 \(language) 4 tsp" && dose.amount == nil)
            #expect(recipe.drink.steps.first?.contains("depending on your taste") == true)
            #expect(!recipe.isCompleteForSocialSave)
        }
    }

    @Test func aCompleteNutPreparationCanStartWithDryHeatAndEndAwayFromIt() throws {
        let recipe = try #require(SocialReader.read(source: short, caption: """
            Macadamia Tea
            1 tsp macadamia butter
            140 ml tea
            Whisk together.
            Macadamia butter
            60 g macadamias
            15 ml neutral oil
            Toast the nuts, then add the oil.
            Take off the heat and blend until smooth.
            """).recipes.first)
        let batch = try #require(recipe.selected.first)
        #expect(batch.items.map(\.amount) == [60, 15])
        #expect(batch.steps == ["Toast the nuts, then add the oil.", "Take off the heat and blend until smooth."])
        #expect(recipe.drink.steps == ["Whisk together."])
    }

    @Test func firstInstructionCanShareTheTitleCueAndRetainEveryDose() throws {
        let directions = [
            "For a pear tonic stir two teaspoons of pear syrup into three ounces of tonic.",
            "Then pour 50 ml ginger juice gently over the top."
        ]
        let result = SocialReader.read(source: short, caption: "A drink for friends", supplemental: directions.enumerated().map {
            .init(kind: .speech, position: 2 * $0.offset, text: $0.element, channel: .spoken)
        })
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name.ingredientKey == "pear tonic")
        #expect(recipe.drink.items.map(\.name) == ["pear syrup", "tonic", "ginger juice"])
        #expect(recipe.drink.items.map(\.amount) == [2, 3, 50])
        #expect(recipe.drink.steps == ["stir two teaspoons of pear syrup into three ounces of tonic.", directions[1]])
    }

    @Test func aPointerToAnUpcomingPreparationIsNotANewServing() throws {
        let drink = "Poppy Espresso\nStir 8 ml poppy sauce into two shots of espresso.\nThe sauce is in the next clip."
        let media = ["Poppy sauce", "20 g poppy seeds", "1 cup sugar", "Heat gently."].enumerated().map {
            SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element)
        }
        let recipe = try #require(SocialReader.read(source: short, caption: drink, supplemental: media).recipes.first)
        #expect(recipe.drink.items.map(\.amount) == [8, 2])
        #expect(recipe.selected.first?.items.map(\.amount) == [20, 1])
        #expect(recipe.drink.steps == ["Stir 8 ml poppy sauce into two shots of espresso."])
    }

    @Test func aDescriptionOfTheSameDrinkCannotEraseAnExplicitTitle() throws {
        let body = [
            SocialEvidence(kind: .frame, position: 2, text: "80 ml mango juice"),
            .init(kind: .frame, position: 4, text: "120 ml green tea"),
            .init(kind: .speech, position: 7, text: "Shake together.")
        ]
        let description = SocialEvidence(kind: .frame, position: 0, text: "Iced mango tea in a large glass.")
        let result = SocialReader.read(source: short, caption: "Mango Green Tea", supplemental: [description] + body)
        let recipe = try #require(result.recipes.first)
        #expect(recipe.drink.name == "Mango Green Tea" && recipe.drink.items.map(\.amount) == [80, 120])
        let other = SocialEvidence(kind: .frame, position: 0, text: "Pear Milk Tea")
        let clash = SocialReader.read(source: short, caption: "Mango Green Tea", supplemental: [other] + body)
        #expect(clash.recipes.allSatisfy { !$0.isCompleteForSocialSave })
    }

    @Test func anUnfamiliarLowercaseNameMustBeConfirmedByItsMeasuredBaseAndMethod() throws {
        for base in ["kefir", "lassan", "jujube nectar"] {
            let drink = "spiced \(base)\nShake 120 ml \(base) with 1 shot espresso.\nAdd 1 tsp date sugar."
            let recipe = try #require(SocialReader.read(source: short, caption: drink).recipes.first)
            #expect(recipe.drink.name.ingredientKey == "spiced \(base)")
            #expect(recipe.drink.items.map(\.amount) == [120, 1, 1])
            #expect(!recipe.isCompleteForSocialSave)
        }
        for text in ["our weekend\n2 oz espresso\n100 ml kefir\nShake well.",
                     "special kefir\n3 oz kefir\n1 tsp spice",
                     "buy kefir\n150 ml kefir\n2 shots espresso\nShake well."] {
            let result = SocialReader.read(source: short, caption: text)
            #expect(result.recipes.isEmpty)
        }
    }

    @Test func partialDirectionsKeepSoftMeasuresSeparateFromTheirNeighbors() throws {
        let text = "Raspberry Tea\nWhisk 20 ml raspberry juice with 1 cup tea and a splash of lemon syrup.\nFroth some almond milk and pour over it."
        let recipe = try #require(SocialReader.read(source: short, caption: text).recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["raspberry juice", "tea", "lemon syrup", "almond milk"])
        #expect(recipe.drink.items.map(\.amount) == [20, 1, nil, nil])
        #expect(recipe.drink.steps.first?.contains("a splash of lemon syrup") == true)
        #expect(recipe.warnings.count >= 2)
    }

    @Test func aMethodCanNameTheUnmeasuredContentsOfADrink() throws {
        let words = ["I spoon sesame butter into the coffee.", "Stir, then add oat milk while warm."]
        let result = SocialReader.read(source: short, caption: "Sesame Latte", supplemental: words.enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset * 4, text: $0.element, channel: .spoken)
        })
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["sesame butter", "coffee", "oat milk"])
        #expect(draft.drink.items.allSatisfy { $0.amount == nil })
        #expect(draft.drink.steps == words)
        #expect(!draft.isCompleteForSocialSave)
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)

        let cards = read("Brewed Citrus Tea", slides: ["black tea + dried citrus peel", "Mix with water.", "Steep and strain."])
        let tea = try #require(cards.recipes.first)
        #expect(tea.drink.items.map(\.name) == ["black tea", "dried citrus peel", "water"])
        #expect(tea.drink.steps == ["Mix with water.", "Steep and strain."])
        #expect(!tea.isCompleteForSocialSave)
    }

    @Test func aSuggestionOrACommerceCaptionNeverSuppliesAnUnmeasuredMethod() {
        for text in ["Milk Tea\nTea + sweetener\nStir and enjoy.",
                     "Creamy Coffee\nGet the milk, cocoa + coffee bundle at checkout.",
                     "Caramel Milk Tea\nDon't add syrup. Avoid mixing sugar with tea.",
                     "Coffee Tonic\nA picture of coffee, ice and tonic water.",
                     "Creamy Coffee\nI want milk + sugar. Love my coffee."] {
            let result = SocialReader.read(source: short, caption: text)
            #expect(result.recipes.isEmpty)
        }
    }

    @Test func rangesAndInformalAmountsCannotConsumeThePreviousExactDose() throws {
        let labels = ["a bit of", "a dash of", "a splash of", "some", "a little"]
        for informal in labels {
            let words = "Whisk 1 shot espresso with two pinches of spice and \(informal) maple syrup. Add as much oat milk as you want."
            let result = SocialReader.read(source: short, caption: "Spice Coffee", supplemental: [
                .init(kind: .speech, position: 3, text: words, channel: .timed)
            ])
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.prefix(2).map(\.name) == ["espresso", "spice"])
            #expect(recipe.drink.items.prefix(2).map(\.amount) == [1, 2])
            #expect(recipe.drink.items.contains { $0.name == "oat milk" && $0.amount == nil })
            #expect(recipe.drink.items.dropFirst(2).allSatisfy { $0.amount == nil })
            #expect(recipe.drink.steps.joined(separator: " ") == words)
            #expect(!recipe.isCompleteForSocialSave && recipe.warnings.count > 1)
            #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
        }
    }

    @Test func namedIngredientThenMeasureInOneCueStillBelongsToItsSection() throws {
        let serving = "Angelica Tea\n75 ml chamomile tea\n10 ml angelica extract\nStir slowly."
        for start in ["Angelica extract: 12 g angelica leaves", "Angelica extract 12 g angelica leaves",
                      "For the angelica extract, 12 g angelica leaves"] {
            let media = [
                SocialEvidence(kind: .speech, position: 5, text: start + " 140 ml water", channel: .spoken),
                SocialEvidence(kind: .speech, position: 8, text: "Steep for fifteen minutes.", channel: .spoken)
            ]
            let recipe = try #require(SocialReader.read(source: short, caption: serving, supplemental: media).recipes.first)
            let batch = try #require(recipe.selected.first, "\(start)")
            #expect(batch.items.map(\.amount) == [12, 140])
            #expect(recipe.drink.items.last?.componentID == batch.id)
            #expect(batch.steps == ["Steep for fifteen minutes."])
        }
        let reverse = "Angelica Tea\nchamomile tea: 75 ml\nangelica extract: 10 ml\nStir slowly."
        let plain = try #require(SocialReader.read(source: short, caption: reverse).recipes.first)
        #expect(plain.drink.items.map(\.amount) == [75, 10] && plain.selected.isEmpty)
    }

    @Test func weakerIngredientClaimsCannotOverrideAnExplicitDoseInsideAPreparation() throws {
        let text = "Pepper Coffee\n90 ml coffee\n8 ml pepper sauce\nWhisk well."
        let card = SocialEvidence(kind: .frame, position: 1, text: "Pepper sauce\n10 g pepper\n55 g sugar\nHeat gently.")
        for other in ["16 g", "3–8 g", "2,500 g"] {
            let audio = SocialEvidence(kind: .speech, position: 6, text: "Pepper sauce \(other) pepper 55 g sugar", channel: .spoken)
            let post = SocialReader.read(source: short, caption: text, supplemental: [card, audio])
            let recipe = try #require(post.recipes.first)
            #expect(recipe.selected.isEmpty && recipe.drink.items.allSatisfy { $0.componentID == nil })
            #expect(recipe.drink.items.map(\.amount) == [90, 8])
            #expect(!recipe.isCompleteForSocialSave && recipe.warnings.count > 1)
            #expect(SocialTicket(owner: "guest", source: short, findings: post).draftForConfirmation == nil)
        }
    }

    @Test func aNewSceneMayNotRewriteACompleteWrittenServing() throws {
        let text = "Rice Mocha\n1 shot espresso\n3 tbsp rice cream\nWhisk the cream until smooth."
        let unrelated = ["Buckwheat Latte", "1 shot espresso", "2 tbsp millet cream", "Stir gently."]
        let preparation = ["Millet cream", "80 g millet", "125 ml water", "Blend."]
        for section in [preparation, unrelated + preparation] {
            let media = section.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset, text: $0.element) }
            let recipe = try #require(SocialReader.read(source: short, caption: text, supplemental: media).recipes.first)
            #expect(recipe.drink.name == "Rice Mocha")
            #expect(recipe.drink.items.map(\.name) == ["espresso", "rice cream"])
            #expect(recipe.drink.items.map(\.amount) == [1, 3])
            #expect(recipe.selected.isEmpty && recipe.drink.items.allSatisfy { $0.componentID == nil })
        }
    }

    @Test func repeatedIngredientNamesKeepTheMostSpecificListedForm() throws {
        let text = "Buckwheat Tea\n1 tbsp buckwheat powder\n35 ml cold water\n70 ml spring water\n2 oz rice milk\nWhisk buckwheat with cold water. Pour in warmed rice milk."
        let draft = try #require(SocialReader.read(source: short, caption: text).recipes.first)
        #expect(draft.drink.items.map(\.name) == ["buckwheat powder", "cold water", "spring water", "rice milk"])
        #expect(draft.warnings.allSatisfy { !$0.contains("which ingredient") })
        #expect(draft.drink.steps.last == "Pour in warmed rice milk.")

        let extra = text + " Add some almond milk."
        let review = try #require(SocialReader.read(source: short, caption: extra).recipes.first)
        #expect(review.drink.items.last?.name == "almond milk" && review.drink.items.last?.amount == nil)
        #expect(!review.isCompleteForSocialSave)
    }

    @Test func conflictingSoftAmountsAreNamedWithoutGuessingWhichIngredientWasUsed() throws {
        for measure in ["pinch", "splash", "dash", "squeeze"] {
            let media = [
                SocialEvidence(kind: .frame, position: 0, text: "Anise Syrup"),
                .init(kind: .speech, position: 2, text: "This is anise syrup. Simmer for 8 minutes. Add 2 cups sugar. Let the sugar dissolve.", channel: .timed),
                .init(kind: .speech, position: 15, text: "Add a \(measure) of nutmeg.", channel: .timed),
                .init(kind: .speech, position: 15, text: "Add a \(measure) of mace.", channel: .spoken)
            ]
            let result = SocialReader.read(source: short, caption: "", supplemental: media)
            let draft = try #require(result.recipes.first)
            #expect(draft.warnings.contains { $0.contains(measure) && $0.contains("ingredient") })
            #expect(draft.drink.items.map(\.name) == ["anise", "sugar"])
            #expect(!draft.drink.steps.joined().contains("nutmeg") && !draft.drink.steps.joined().contains("mace"))
            #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
        }
    }

    @Test func aNewMeasureStartsAtTheWholeNumberAndUnitBoundary() {
        for line in ["2 tbsp", "3.75oz oat milk", "one cup of water", "1½ tsp spice", "three shots", "a quarter cup tea", ".5 g coffee", "½ ml"] {
            #expect(SocialRecipeDrafts.beginsMeasurement(line), "\(line)")
        }
        for line in ["ashot", "2", "1 glass", "cocoa: 8 g", ". oz", "2 gross", "one gramophone", "oneglass", "ml water"] {
            #expect(!SocialRecipeDrafts.beginsMeasurement(line), "\(line)")
        }
    }

    @Test func previouslyNamedPreparationsLinkToAFullMeasureInEachMedium() throws {
        for name in ["Nightfall", "Copper Veil", "Crimson Powder", "Pepper Bloom"] {
            let preparation = [name, "7 g toasted petals", "9 g cacao", "Grind finely.", "Cool."]
            let serving = ["Moonlit Chai", "Stir 2 tsp \(name) into 140 ml chai.", "Serve over ice."]
            let rows = preparation + serving
            let media: [SocialEvidence.Kind] = [.slide, .frame, .speech]
            for kind in media {
                let evidence = rows.enumerated().map {
                    SocialEvidence(kind: kind, position: $0.offset + 1, text: $0.element)
                }
                let result = SocialReader.read(source: short, caption: "", supplemental: evidence)
                let draft = try #require(result.recipes.first, "\(name) in \(kind)")
                #expect(result.recipes.count == 1 && draft.drink.name == serving[0])
                #expect(draft.drink.steps == Array(serving.dropFirst()))
                #expect(draft.drink.items.map(\.amount) == [2, 140])
                let batch = try #require(draft.selected.first, "\(name) in \(kind)")
                #expect(batch.name.ingredientKey == name.ingredientKey)
                #expect(batch.items.map(\.amount) == [7, 9] && batch.steps == ["Grind finely.", "Cool."])
                #expect(draft.drink.items.first?.componentID == batch.id)
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func aServingOnAnotherCardKeepsItsOwnMeasuredDoseAndMethod() throws {
        let batch = "Star Compass\n80 millilitres water\n25 grams nettles\nSteep for ten minutes."
        let drink = "Aurora Tea\n120 ml brewed tea\n10 ml Star Compass\nStir gently."
        let pages = [[batch, drink], [drink, batch], [batch + "\n" + drink]]
        for sequence in pages {
            let result = read("A drink for the trail", slides: sequence)
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name == "Aurora Tea" && draft.drink.steps == ["Stir gently."])
            #expect(draft.drink.items.map(\.amount) == [120, 10])
            let part = try #require(draft.selected.first)
            #expect(part.steps == ["Steep for ten minutes."])
            #expect(part.items.map(\.amount) == [80, 25])
            #expect(draft.drink.items.last?.componentID == part.id)
        }
    }

    @Test func aCompleteLaterDrinkCanReferenceASeparateTrackByItsExactName() throws {
        let earlier = "Midsummer Gold\n45 g fruit\n75 ml water\nBlend until smooth."
        let drink = "Sunset Spritz\nMix one tablespoon of Midsummer Gold with six ounces of sparkling water."
        let spoken = SocialEvidence(kind: .speech, position: 9, text: drink, channel: .spoken)
        let image = SocialEvidence(kind: .frame, position: 1, text: earlier)
        for (caption, blocks) in [("", [image, spoken]), (earlier, [spoken]), (drink, [image])] {
            let result = SocialReader.read(source: short, caption: caption, supplemental: blocks)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name == "Sunset Spritz" && draft.drink.items.map(\.amount) == [1, 6])
            let part = try #require(draft.selected.first)
            #expect(part.items.map(\.amount) == [45, 75] && part.steps == ["Blend until smooth."])
            #expect(draft.drink.items.first?.componentID == part.id)
        }
    }

    @Test func distinctServingsInOneStreamKeepDifferentDosesOfTheSamePreparation() throws {
        let preparation = "Green Velvet\n20 g pumpkin seeds\n9 g matcha\nGrind finely."
        let first = "Lantern Latte\n1 tsp Green Velvet\n150 ml milk\nWhisk well."
        let next = "Sunrise Tea\n2 tsp Green Velvet\n75 ml tea\nShake vigorously."
        for kind in [SocialEvidence.Kind.slide, .frame, .speech] {
            let parts = [preparation, first, next].enumerated().map {
                SocialEvidence(kind: kind, position: $0.offset + 1, text: $0.element)
            }
            let result = SocialReader.read(source: short, caption: "", supplemental: parts)
            #expect(result.recipes.map(\.drink.name) == ["Lantern Latte", "Sunrise Tea"])
            #expect(result.recipes.map(\.drink.steps) == [["Whisk well."], ["Shake vigorously."]])
            #expect(result.recipes.map { $0.drink.items.compactMap(\.amount) } == [[1, 150], [2, 75]])
            #expect(result.recipes.allSatisfy { $0.selected.count == 1 && $0.multipleFromPost == true })
            #expect(Set(result.recipes.flatMap(\.selected).map(\.id)).count == 1)
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            ticket.confirm(.whenReady)
            ticket.minimize()
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            let decoded = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
            #expect(decoded.valid && decoded.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func anUnrelatedIncompleteOrUnmeasuredItemCannotBecomeAComponent() {
        let serving = "Island Coffee\n130 ml coffee\n15 ml Winter Meadow\nMix thoroughly."
        let main = SocialEvidence(kind: .frame, position: 9, text: serving)
        for heading in ["Winter", "Meadow", "Winter Meadows", "Spiced Winter Meadow", "Our delivery schedule"] {
            let earlier = SocialEvidence(kind: .frame, position: 1, text: heading + "\n2 cups water\n5 g fruit\nSimmer.")
            let result = SocialReader.read(source: short, caption: "", supplemental: [earlier, main])
            #expect(result.recipes.allSatisfy { $0.selected.isEmpty })
            #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }
        let card = "Winter Meadow\n1 cup water\n5 g leaves\nSteep and chill."
        for row in ["Winter Meadow", "Winter Meadow: to taste", "Some Winter Meadow"] {
            let text = "Island Coffee\n130 ml coffee\n50 ml milk\n\(row)\nStir."
            let result = read("House menu", slides: [card, text])
            #expect(result.recipes.allSatisfy { $0.selected.isEmpty })
        }
    }

    @Test func aTitleCardAndAnExplicitUseCanFrameAnEarlierPreparation() throws {
        let beginning = ["Citron Cloud", "1 tsp citrus zest", "80 ml milk", "Froth vigorously.", "Chill for 3 minutes."]
        let steps = [
            ["100 ml black tea", "5 ml Citron Cloud", "Mix lightly."],
            ["5 ml Citron Cloud", "100 ml black tea", "Mix lightly."],
            ["Mix 100 ml black tea with 5 ml Citron Cloud."]
        ]
        for use in steps {
            let blocks = (beginning + use).enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset, text: $0.element)
            }
            let card = read("Autumn Tea", slides: [beginning.joined(separator: "\n"),
                                                     (["For one serving:"] + use).joined(separator: "\n")])
            for result in [SocialReader.read(source: short, caption: "Autumn Tea", supplemental: blocks), card] {
                let item = try #require(result.recipes.first)
                #expect(item.drink.name == "Autumn Tea")
                #expect(item.drink.steps == Array(use.suffix(1)))
                #expect(item.drink.items.count == 2)
                let batch = try #require(item.selected.first)
                #expect(batch.steps == ["Froth vigorously.", "Chill for 3 minutes."])
                #expect(batch.items.map(\.amount) == [1, 80])
                #expect(item.drink.items.first { $0.componentID == batch.id }?.amount == 5)
            }
        }
    }

    @Test func oneNarratedPassageKeepsTheExactSentencesOfEachMethod() throws {
        let text = "Red Dust. 7.5 g dried berries. 45 g sugar. Grind until fine. Sift. Midnight Mocha. Whisk 2 tsp Red Dust with 1 cup coffee. Serve warm."
        let speech = SocialEvidence(kind: .speech, position: 0, text: text, channel: .spoken)
        for result in [SocialReader.read(source: short, caption: "", supplemental: [speech]),
                       SocialReader.read(source: short, caption: text)] {
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.name == "Midnight Mocha")
            #expect(draft.drink.items.map(\.amount) == [2, 1])
            #expect(draft.drink.steps == ["Whisk 2 tsp Red Dust with 1 cup coffee.", "Serve warm."])
            let batch = try #require(draft.selected.first)
            #expect(batch.steps == ["Grind until fine.", "Sift."])
            #expect(batch.items.map(\.amount) == [7.5, 45])
        }
    }

    @Test func aHeadingByItselfCannotJustifyCombiningUnrelatedInstructions() {
        let batch = "Citrus Breeze\n2 tsp dried peel\n10 g sugar\nGrind coarsely."
        let use = "3 g Citrus Breeze\n80 ml tea\nMix together."
        for pages in [[batch, "An unrelated scene", use], [batch, "More ideas tomorrow", use],
                      [batch, "1 tsp lemon zest\nSprinkle it on top."]] {
            let result = read("Blossom Tea", slides: pages)
            #expect(result.recipes.allSatisfy { $0.selected.isEmpty && !$0.isCompleteForSocialSave })
        }
        for title in ["At our shop", "Weekend meals", "100 ways to cook", "Equipment tips"] {
            let result = read(title, slides: [batch, use])
            #expect(result.recipes.allSatisfy { $0.selected.isEmpty })
        }
    }

    @Test func aBeverageTitleAndFirstCommandCanShareOneUnpunctuatedCue() throws {
        let base = "Dewdrop. 40 g sugar. 50 ml citrus juice. Simmer. Cool."
        for title in ["Sunny Cold Brew", "Coral Espresso", "Evening Matcha"] {
            let command = "Whisk 12 ml Dewdrop with 80 ml oat milk."
            let media = [
                SocialEvidence(kind: .speech, position: 0, text: base, channel: .spoken),
                SocialEvidence(kind: .speech, position: 8, text: "\(title) \(command)", channel: .spoken)
            ]
            let draft = try #require(SocialReader.read(source: short, caption: "", supplemental: media).recipes.first)
            #expect(draft.drink.name == title && draft.drink.steps == [command])
            #expect(draft.drink.items.map(\.amount) == [12, 80])
            #expect(draft.selected.first?.items.map(\.amount) == [40, 50])
            #expect(draft.selected.first?.steps == ["Simmer.", "Cool."])
        }

        for label in ["The weekend", "Favorite new blender", "Gift boxes for sale"] {
            let row = base + " \(label) mix 5 ml Dewdrop with 7 ml fruit juice."
            let post = SocialReader.read(source: short, caption: "", supplemental: [.init(kind: .speech, position: 0, text: row)])
            #expect(post.recipes.allSatisfy { $0.selected.isEmpty && !$0.isCompleteForSocialSave })
        }
    }

    @Test func anIngredientListWithoutASecondNameCannotManufactureAServing() {
        let batch = "Frosted Pear\n1 cup fruit juice\n2 tsp lemon peel\nBlend."
        let list = "20 ml Frosted Pear\n100 ml water\nStir gently."
        for kind in [SocialEvidence.Kind.slide, .frame, .speech] {
            let post = SocialReader.read(source: short, caption: "", supplemental: [
                .init(kind: kind, position: 1, text: batch), .init(kind: kind, position: 2, text: list)
            ])
            #expect(post.recipes.allSatisfy { $0.selected.isEmpty && !$0.isCompleteForSocialSave })
        }
    }

    @Test func aSpokenArticleDoesNotChangeAReferencedPreparationName() throws {
        let card = "Deep Blue\n125 ml water\n4 g dried flowers\nSteep for six minutes."
        for qualifier in ["the", "your", "our", "my", "this"] {
            let command = "Mix one teaspoon of \(qualifier) Deep Blue with 2 oz black tea."
            let post = SocialReader.read(source: short, caption: "Evening Tea\n" + command,
                                         supplemental: [.init(kind: .frame, position: 1, text: card)])
            let draft = try #require(post.recipes.first)
            let preparation = try #require(draft.selected.first, "\(qualifier)")
            #expect(preparation.name == "Deep Blue")
            #expect(draft.drink.items.first?.name == preparation.name)
            #expect(draft.drink.items.first?.componentID == preparation.id)
            #expect(draft.drink.items.first?.amount == 1)
            #expect(draft.drink.steps == [command])
        }
        let alternative = "Evening Tea\nMix one teaspoon of the spiced Deep Blue with 2 oz black tea."
        let separate = SocialReader.read(source: short, caption: alternative,
                                         supplemental: [.init(kind: .frame, position: 1, text: card)])
        #expect(separate.recipes.allSatisfy { $0.selected.isEmpty })
    }

    @Test func anExactReferenceCanUseLocalMeasuresAndDistinctMethodLanguage() throws {
        let batch = "Bruma Azul\n60 ml de agua\n2 cucharaditas de miel\nMezcla todo."
        let drink = "Iced Matcha\nMezcla 1 cucharada de Bruma Azul con 140 ml de leche."
        let result = SocialReader.read(source: short, caption: batch + "\n" + drink)
        let draft = try #require(result.recipes.first)
        let component = try #require(draft.selected.first)
        #expect(component.items.map(\.amount) == [60, 2])
        #expect(component.steps == ["Mezcla todo."])
        #expect(draft.drink.items.map(\.amount) == [1, 140])
        #expect(draft.drink.items.first?.componentID == component.id)
        #expect(draft.drink.steps == ["Mezcla 1 cucharada de Bruma Azul con 140 ml de leche."])
    }

    @Test func aLooseConflictingDoseCanBelongToAnEarlierServing() throws {
        let first = "Recipe: Autumn Mocha\n8 g cocoa\n160 ml milk\nMix thoroughly."
        let second = "Recipe: Ginger Tea\n100 ml tea\n2 tsp honey\nShake with ice."
        for words in ["3 g cocoa", "Correction: use just 3 g cocoa in that mocha."] {
            for kind in [SocialEvidence.Kind.frame, .speech] {
                let post = SocialReader.read(source: short, caption: first + "\n" + second,
                    supplemental: [.init(kind: kind, position: 9, text: words)])
                #expect(post.recipes.count == 2)
                let mocha = try #require(post.recipes.first)
                #expect(mocha.drink.items.first?.quantity == "8 g")
                #expect(mocha.warnings.contains { $0.contains("8 g") && $0.contains("3 g") })
                #expect(!mocha.isCompleteForSocialSave)
                #expect(post.recipes.last?.drink.steps == ["Shake with ice."])
            }
        }
    }

    @Test func matchingAndConflictingDosesInACollectionStayScopedToTheirServing() throws {
        let first = "Recipe: Garden Tea\n25 ml lime juice\n180 ml tea\nShake."
        let second = "Recipe: Spring Fizz\n10 ml lime juice\n100 ml soda\nStir."
        func readDose(_ text: String) -> [RecipeImport] {
            SocialReader.read(source: short, caption: first + "\n" + second,
                supplemental: [.init(kind: .speech, position: 3, text: text)]).recipes
        }
        let named = readDose("For the Garden Tea, add 12 ml lime juice.")
        #expect(named.first?.warnings.contains { $0.contains("25 ml") && $0.contains("12 ml") } == true)
        #expect(named.last?.drink.steps == ["Stir."])
        #expect(named.last?.warnings.contains { $0.contains("12 ml") } == false)
        let loose = readDose("Add 40 ml lime juice.")
        #expect(loose.count == 2 && loose.allSatisfy { !$0.isCompleteForSocialSave })
        #expect(loose.allSatisfy { $0.warnings.contains { $0.contains("40 ml") } })
        let agreed = readDose("Garden Tea\n25 milliliters lime juice\nSpring Fizz\n10 ml lime juice")
        #expect(agreed.count == 2 && agreed.allSatisfy { $0.warnings.allSatisfy { !$0.contains("mentions") } })
        #expect(agreed.map(\.drink.steps) == [["Shake."], ["Stir."]])
        let cards = read("", slides: [
            "Cedar Mocha\nIngredients:\n180 ml milk\n1 shot espresso\nMethod:\nMix well.",
            "Birch Mocha\nIngredients:\n90 ml milk\n2 shots espresso\nMethod:\nStir."
        ])
        #expect(cards.recipes.count == 2 && cards.recipes.allSatisfy { $0.warnings.count == 1 })
    }

    @Test func aWrittenMethodCannotContradictItsOwnMeasuredListWithoutReview() throws {
        for label in ["ginger syrup", "of the ginger syrup"] {
            let text = "Recipe: Orchard Tea\n15 ml ginger syrup\n140 ml black tea\nStir with 8 ml \(label)."
            let post = SocialReader.read(source: short, caption: text)
            let draft = try #require(post.recipes.first)
            #expect(draft.drink.items.first?.quantity == "15 ml")
            #expect(draft.warnings.contains { $0.contains("15 ml") && $0.contains("8 ml") })
            #expect(!draft.isCompleteForSocialSave)
            let ticket = SocialTicket(owner: "guest", source: short, findings: post)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        }
    }

    @Test func aSpokenMeasurementCanEndInAPlaceAndTime() throws {
        let text = "Recipe: Sunset Tea\n18 ml orange juice\n130 ml white tea\nShake well."
        for unit in ["millilitres", "milliliters"] {
            let post = SocialReader.read(source: short, caption: text, supplemental: [
                .init(kind: .speech, position: 4, text: "I used 50 \(unit) of orange juice in my drink today.")
            ])
            let draft = try #require(post.recipes.first)
            #expect(draft.warnings.contains { $0.contains("18 ml") && $0.contains("50") })
            #expect(draft.drink.items.map(\.name) == ["orange juice", "white tea"])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func aSpokenServingContextDoesNotBecomeAnotherIngredientOnACard() throws {
        let printed = "Citrus Tea\n10 ml grapefruit juice\n125 ml iced tea\nStir well."
        for note in ["in my drink today", "in the cup this time", "for this serving", "today", "in our tea today"] {
            for dose in [10, 20] {
                let post = SocialReader.read(source: short, caption: "Morning recipe", supplemental: [
                    .init(kind: .frame, position: 0, text: printed),
                    .init(kind: .speech, position: 0, text: "We used \(dose) ml of grapefruit juice \(note)."),
                    .init(kind: .speech, position: 3, text: "Stir well.")
                ])
                let draft = try #require(post.recipes.first)
                #expect(draft.drink.items.map(\.name) == ["grapefruit juice", "iced tea"], "\(note)")
                #expect(draft.drink.items.map(\.amount) == [10, 125])
                #expect(draft.warnings.contains { $0.contains("10 ml") && $0.contains("20") } == (dose == 20))
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func aSpokenBatchDoseDoesNotCreateAnExtraServingItem() throws {
        let card = "Citrus Tea\n10 ml grapefruit juice\n125 ml iced tea\nStir well."
        for context in ["per batch", "for this batch", "in our batch"] {
            let post = SocialReader.read(source: short, caption: "Today's recipe", supplemental: [
                .init(kind: .frame, position: 0, text: card),
                .init(kind: .speech, position: 1, text: "I used 40 ml grapefruit juice \(context).")
            ])
            let draft = try #require(post.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["grapefruit juice", "iced tea"])
            #expect(draft.drink.items.map(\.amount) == [10, 125])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func aSinglePhotoCanHoldTwoCardsAndIndependentDirections() throws {
        let left = "Dawn Latte\n160 ml oat milk\n1 shot espresso\nFroth well."
        let right = "Citrus Tea\n120 ml black tea\n20 ml orange juice\nStir over ice."
        for pages in [[left, right], [left + "\n" + right]] {
            let post = read("", slides: pages)
            #expect(post.recipes.map(\.drink.name) == ["Dawn Latte", "Citrus Tea"])
            #expect(post.recipes.map(\.drink.steps) == [["Froth well."], ["Stir over ice."]])
            #expect(post.recipes.map { $0.drink.items.map(\.amount) } == [[160, 1], [120, 20]])
            #expect(post.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }
    }

    @Test func aStatedRevisionNeedsReviewWhereverTheCreatorPutsIt() throws {
        let written = "Recipe: Meadow Latte\n25 ml spiced honey\n160 ml milk\nStir over ice."
        let second = "Recipe: Berry Tea\n150 ml tea\n1 tsp jam\nShake."
        for words in ["I actually used 7 ml spiced honey.", "Use 7 ml of the spiced honey instead of 25 ml.",
                      "Correction: use 7 ml spiced honey in that latte.",
                      "Correction: 7 ml spiced honey instead."] {
            for caption in [written, written + "\n" + second] {
                let post = SocialReader.read(source: short, caption: caption, supplemental: [
                    .init(kind: .speech, position: 1, text: words)
                ])
                let draft = try #require(post.recipes.first)
                #expect(!draft.isCompleteForSocialSave)
                #expect(draft.warnings.contains { $0.contains("25 ml") && $0.contains("7 ml") })
            }
        }
        let revised = SocialReader.read(source: short, caption: written + "\nCorrection: 7 ml spiced honey.")
        let draft = try #require(revised.recipes.first)
        #expect(draft.warnings.contains { $0.contains("25 ml") && $0.contains("7 ml") })
        #expect(SocialTicket(owner: "guest", source: short, findings: revised).draftForConfirmation == nil)
    }

    @Test func independentMeasuredCardsCanHaveOriginalNamesOnPhotosAndInFrames() throws {
        let coffee = "Woodland Latte\n140 ml almond milk\n2 shots espresso\nSteam slowly."
        for title in ["Emerald Sky", "Coconut Cooler", "Tangerine Tonic"] {
            let other = title + "\n20 ml lemon juice\n110 ml soda\nShake over ice."
            let photo = read("", slides: [coffee + "\n" + other])
            let frames: [SocialEvidence] = [
                .init(kind: .frame, position: 1, text: coffee),
                .init(kind: .frame, position: 4, text: other)
            ]
            let movie = SocialReader.read(source: short, caption: "", supplemental: frames)
            let roundup = SocialReader.read(source: short, caption: "Two more drinks for the weekend", supplemental: frames)
            for post in [photo, movie, roundup] {
                #expect(post.recipes.map(\.drink.name) == ["Woodland Latte", title])
                #expect(post.recipes.map(\.drink.steps) == [["Steam slowly."], ["Shake over ice."]])
                #expect(post.recipes.map { $0.drink.items.map(\.amount) } == [[140, 2], [20, 110]])
                #expect(post.recipes.allSatisfy { !$0.isCompleteForSocialSave })
            }
        }
        let unrelated = "Oat Crumble\n10 g almonds\n2 g oats\nMix gently."
        let post = read("", slides: [coffee + "\n" + unrelated])
        #expect(post.recipes.map(\.drink.name) == ["Woodland Latte"])
        #expect(post.recipes.first?.drink.steps == ["Steam slowly."])
        let unsafe = "Craft Supplies\n10 g glue\n2 g glitter\nMix gently."
        #expect(read("", slides: [coffee + "\n" + unsafe]).recipes.isEmpty)
    }

    @Test func differingPhotoCardsWithTheSameNameCannotLookComplete() throws {
        let base = "Lantern Latte\n110 ml milk\n2 shots espresso\nStir."
        let expanded = base.replacingOccurrences(of: "Stir.", with: "1 tsp maple syrup\nStir.")
        for pages in [[base, expanded], [expanded, base]] {
            let post = read("", slides: pages)
            #expect(post.recipes.count == 1)
            #expect(post.recipes.first?.drink.items.map(\.name) == ["milk", "espresso", "maple syrup"])
            #expect(post.recipes.first?.warnings.count ?? 0 > 1)
        }
        for second in [base + "\nGarnish with citrus.", base.replacingOccurrences(of: "milk", with: "apple juice")] {
            let post = read("Drinks at home", slides: [base, second])
            #expect(post.recipes.count == 1)
            #expect(post.recipes.first?.warnings.count ?? 0 > 1)
            #expect(SocialTicket(owner: "guest", source: source, findings: post).draftForConfirmation == nil)
        }
    }

    @Test func servingHeadingsCloseAnIntroductionWithoutLosingTheDrinkOrItsPreparation() throws {
        let intro = "Recipe: Red Kite Mocha\nI first made this one after a mountain walk. My friends wanted the steps."
        let batch = "For the Plum Silk:\n65 g plums\n60 ml water\nSimmer until soft."
        let portions = "12 ml Plum Silk\n130 ml coffee\nMix over ice."
        for heading in ["For one Red Kite Mocha:", "For each mocha:", "For your Red Kite Mocha:",
                        "For 1 mocha:", "For one serving:"] {
            let serving = heading + "\n" + portions
            for sections in [[batch, serving], [serving, batch]] {
                let text = ([intro] + sections).joined(separator: "\n")
                let result = SocialReader.read(source: short, caption: text)
                #expect(result.recipes.count == 1, "\(heading)")
                #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
                let drink = try #require(result.recipes.first)
                #expect(drink.drink.name == "Red Kite Mocha")
                #expect(drink.drink.items.map(\.name) == ["Plum Silk", "coffee"])
                #expect(drink.drink.items.map(\.amount) == [12, 130])
                #expect(drink.drink.steps == ["Mix over ice."])
                let component = try #require(drink.selected.first)
                #expect(drink.drink.items.first?.componentID == component.id)
                #expect(component.items.map(\.name) == ["plums", "water"])
                #expect(component.items.map(\.amount) == [65, 60])
                #expect(component.steps == ["Simmer until soft."])
            }
        }
    }

    @Test func aRepeatedServingHeadingMustNotReplaceMeasuredDetailsOrAnotherDrink() {
        let batch = "Birch Syrup\n90 ml water\n55 g sugar\nSimmer gently."
        let serving = "For one Lake Tea:\n1 tsp Birch Syrup\n175 ml black tea\nStir."
        for opening in ["Coastal Latte", "Lake Tea\n2 tsp Birch Syrup\n80 ml water", "Lake Tea\nStir with 2 tsp Birch Syrup."] {
            let text = [opening, batch, serving].joined(separator: "\n")
            let explicit = SocialRecipeDrafts.read(source: short, caption: text, evidence: []) ?? []
            #expect(explicit.allSatisfy { $0.selected.isEmpty })
        }
    }

    @Test func compactIngredientEquationsKeepTheMethodAndImageDescriptionSeparate() throws {
        for spoon in ["1 3/4", "1¾"] {
            let list = "\(spoon) tsp date syrup + ½ cup soy milk + 2 shots espresso"
            for next in [" → Whisk well ➜ Pour into a mug", "\n➡️ Whisk well\n→ Pour into a mug"] {
                let text = "Terrace Latte\nI make this latte when I have a quiet morning.\n" + list + next
                let post = SocialReader.read(source: short, caption: text, supplemental: [
                    .init(kind: .frame, position: 0, text: "A glass of iced coffee.")
                ])
                let draft = try #require(post.recipes.first)
                #expect(draft.drink.name == "Terrace Latte")
                #expect(draft.drink.items.map(\.name) == ["date syrup", "soy milk", "espresso"])
                #expect(draft.drink.items.map(\.amount) == [1.75, 0.5, 2])
                #expect(draft.drink.items.map(\.unit) == ["tsp", "cup", "shots"])
                #expect(draft.drink.steps == ["Whisk well", "Pour into a mug"])
                #expect(!draft.isCompleteForSocialSave)
            }
        }
    }

    @Test func aNamedUnmeasuredNarrationRequiresReviewAndIndependentObjects() throws {
        func narration(_ words: String) -> SocialFindings {
            SocialReader.read(source: short, caption: "", supplemental: [
                .init(kind: .speech, position: 1, text: words, channel: .spoken)
            ])
        }
        let combined = narration("Lantern Latte. Combine espresso and maple syrup. Steam oat milk. Stir.")
        #expect(combined.recipes.first?.drink.items.map(\.name) == ["espresso", "maple syrup", "oat milk"])
        #expect(combined.recipes.first?.isCompleteForSocialSave == false)
        let listed = narration("Pear Tea. Add pear juice, honey and tea. Stir gently.")
        #expect(listed.recipes.first?.drink.items.map(\.name) == ["pear juice", "honey", "tea"])
        let brewed = narration("Isle Mocha. Brew coffee. Add cocoa and milk. Stir.")
        #expect(brewed.recipes.first?.drink.items.map(\.name) == ["coffee", "cocoa", "milk"])
        let text = "Lantern Latte. Mix the espresso with the honey. Froth the milk. Stir."
        let result = narration(text)
        let drink = try #require(result.recipes.first)
        #expect(drink.drink.name == "Lantern Latte")
        #expect(drink.drink.items.map(\.name) == ["espresso", "honey", "milk"])
        #expect(drink.drink.items.allSatisfy { $0.amount == nil && $0.unit.isEmpty })
        #expect(drink.drink.steps == ["Mix the espresso with the honey.", "Froth the milk.", "Stir."])
        #expect(!drink.isCompleteForSocialSave)
        #expect(SocialTicket(owner: "guest", source: short, findings: result).draftForConfirmation == nil)
        for incomplete in ["Lantern Latte. Add espresso. Stir.", "Mix the espresso with honey. Froth the milk.",
                           "Lantern Latte. Mix espresso and milk and honey."] {
            #expect(narration(incomplete).recipes.isEmpty)
        }
    }

    @Test func aServingCountCannotHideAnIngredientListOrBecomeAnIngredient() throws {
        let amounts = "2 shots espresso + ¾ cup soy milk + 2 tsp date syrup + 1/2 tsp nutmeg"
        for name in ["Alpine Latte", "Alpine Shake"] {
            for count in ["Serves 3", "Serves three", "Makes one", "Yield: a single glass", "3 servings"] {
                let caption = "\(name)\nWe love this at brunch!\n\(amounts)\n→ Mix until smooth\n→ Pour into a cup\n\(count)"
                let result = SocialReader.read(source: short, caption: caption, supplemental: [
                    .init(kind: .frame, position: 0, text: "A finished glass on the table.")
                ])
                let recipe = try #require(result.recipes.first)
                let context = "\(name) / \(count)"
                #expect(recipe.drink.yield == count, "\(context)")
                #expect(recipe.drink.items.map(\.name) == ["espresso", "soy milk", "date syrup", "nutmeg"], "\(context)")
                #expect(recipe.drink.items.map(\.amount) == [2, 0.75, 2, 0.5], "\(context)")
                #expect(recipe.drink.steps == ["Mix until smooth", "Pour into a cup"], "\(context)")
                #expect(!recipe.isCompleteForSocialSave)
            }
        }
        let base = "Rose Latte\n\(amounts)\nWhisk well."
        let conflict = SocialReader.read(source: short, caption: base + "\nServes 2\nServes 4")
        #expect(conflict.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        let unrelated = SocialReader.read(source: short, caption: base,
            supplemental: [.init(kind: .frame, position: 40, text: "Makes 4 glasses")])
        #expect(unrelated.recipes.first?.drink.yield == "")
    }

    @Test func unmeasuredMethodKeepsTheVesselInTheStepOnly() throws {
        for vessel in ["a large mug", "a jar", "your blender", "the mixing bowl"] {
            let directions = "Mix espresso with vanilla syrup in \(vessel)."
            let facts = SocialReader.read(source: short, caption: "On my days off.", supplemental: [
                .init(kind: .speech, position: 2, text: "Maple Latte."),
                .init(kind: .speech, position: 6, text: directions),
                .init(kind: .speech, position: 10, text: "Froth the milk and pour it in.")
            ])
            let recipe = try #require(facts.recipes.first, "\(vessel)")
            #expect(recipe.drink.steps.first == directions)
            #expect(recipe.drink.items.map(\.name) == ["espresso", "vanilla syrup", "milk"])
            #expect(recipe.drink.items.allSatisfy { $0.amount == nil && $0.unit.isEmpty })
            #expect(!recipe.isCompleteForSocialSave)
        }
    }

    @Test func aServingSuggestionDoesNotInheritAnEarlierMeasuredList() throws {
        let caption = "Recipe for Orchard Syrup:\n- 85 ml water\n- 30 g sugar\n- 2 g cloves\nSimmer for ten minutes.\nCool completely."
        for kind in [SocialEvidence.Kind.speech, .frame] {
            for ending in ["Mint Latte", "Hazelnut Foam", "I make a Birch Mocha.", "Coconut Tea."] {
                let parts = ["85 ml water", "30 g sugar", "2 g cloves", "Simmer for ten minutes.", ending]
                let proof = parts.enumerated().map {
                    SocialEvidence(kind: kind, position: $0.offset * 5, text: $0.element)
                }
                let result = SocialReader.read(source: short, caption: caption, supplemental: proof)
                #expect(result.recipes.map(\.drink.name) == ["Orchard Syrup"], "\(kind) \(ending)")
                let recipe = try #require(result.recipes.first)
                #expect(recipe.drink.items.map(\.name) == ["water", "sugar", "cloves"])
                #expect(recipe.drink.steps.count == 2)
            }
        }
    }

    @Test func aWrittenBatchKeepsItsOwnMeasuresWhenSpeechEndsOnASeparateTitle() throws {
        let caption = """
        Recipe for Cardamom Honey Syrup:
        - 2 cups water
        - 1 cup wildflower honey
        - 1 tsp ground cardamom
        Simmer on medium heat for 8 minutes and let it cool.
        - 1 tsp vanilla extract
        - 1 tsp lemon juice
        """
        let words = ["Add two cups of water and one cup of honey.", "Stir in one teaspoon of ground cardamom.",
                     "Simmer for 8 minutes.", "Once cool, add one teaspoon of vanilla extract and one teaspoon of lemon juice.",
                     "Whipped cream.", "Hazelnut Foam."]
        for channel in [SocialEvidence.Channel.timed, .spoken] {
            let blocks = words.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 4 + 1, text: $0.element, channel: channel)
            }
            let result = SocialReader.read(source: short, caption: caption, supplemental: blocks)
            #expect(result.recipes.map(\.drink.name) == ["Cardamom Honey Syrup"])
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.name).contains("wildflower honey"))
            #expect(recipe.drink.items.count == 5)
            #expect(recipe.drink.steps.last?.contains("vanilla extract") == true)
        }
    }

    @Test func independentlyNamedPreparationsCanUseTheSameIngredients() throws {
        let list = "85 ml water\n30 g sugar\n2 g cloves"
        let caption = "Recipe for Orchard Syrup:\n\(list)\nSimmer for ten minutes.\nCool completely."
        let other = "Spiced Tea\n\(list)\nSteep for ten minutes.\nStrain and serve over ice."
        let result = SocialReader.read(source: short, caption: caption,
                                       supplemental: [.init(kind: .frame, position: 28, text: other)])
        #expect(result.recipes.map(\.drink.name) == ["Orchard Syrup", "Spiced Tea"])
        #expect(result.recipes.last?.drink.steps.contains("Steep for ten minutes.") == true)
        let unrelated = "Grove Coffee\n10 ml Apricot Syrup\n150 ml coffee\nStir and serve."
        let separate = SocialReader.read(source: short, caption: caption,
                                         supplemental: [.init(kind: .frame, position: 28, text: unrelated)])
        #expect(separate.recipes.map(\.drink.name) == ["Orchard Syrup", "Grove Coffee"])
        #expect(separate.recipes.allSatisfy { $0.selected.isEmpty })
    }

    @MainActor
    @Test func aMeasuredReferenceToACaptionBatchPersistsBothLibraryRecordsOnce() throws {
        let caption = "Recipe for Orchard Syrup:\n85 ml water\n30 g sugar\n2 g cloves\nSimmer for ten minutes.\nCool completely."
        let usesBatch = "Grove Coffee\n10 ml Orchard Syrup\n150 ml coffee\nStir and serve."
        let withDrink = SocialReader.read(source: short, caption: caption,
                                         supplemental: [.init(kind: .frame, position: 28, text: usesBatch)])
        #expect(withDrink.recipes.map(\.drink.name) == ["Grove Coffee"])
        let serving = try #require(withDrink.recipes.first)
        #expect(serving.selected.map(\.name) == ["Orchard Syrup"])
        let prep = try #require(serving.selected.first)
        #expect(serving.drink.items.first?.componentID == prep.id)
        #expect(serving.drink.items.first?.amount == 10 && serving.drink.items.first?.unit == "ml")
        #expect(serving.drink.steps == ["Stir and serve."])
        #expect(prep.steps == ["Simmer for ten minutes.", "Cool completely."])
        #expect(prep.items.map(\.name) == ["water", "sugar", "cloves"])
        #expect(prep.items.compactMap(\.amount) == [85, 30, 2])
        #expect(!serving.isCompleteForSocialSave)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let drinkID = try store.accept(serving, owner: .guest)
        let reopened = HomeRecipeWorkspaceStore(root: root)
        reopened.activate(.guest)
        #expect(try reopened.accept(serving, owner: .guest) == drinkID)
        #expect(reopened.workspace.libraryItems.count == 2)
        let syrup = try #require(reopened.workspace.libraryItems.first { $0.isComponent })
        let drink = try #require(reopened.workspace.record(drinkID)?.original?.content)
        #expect(syrup.original?.content.name == "Orchard Syrup")
        #expect(syrup.original?.content.ingredients.count == 3)
        #expect(syrup.original?.content.steps.count == 2)
        #expect(drink.ingredients.first?.recipe == syrup.reference)
        #expect(drink.ingredients.first?.amount == 10)
    }

    @Test func unrelatedMachineLabelsCannotGiveRepeatedPortionsTheirOwnMethod() {
        let caption = "Recipe for Clove Syrup:\n85 ml water\n30 g sugar\n2 g cloves\nSimmer until fragrant."
        let shared: [SocialEvidence] = [
            .init(kind: .frame, position: 0, text: "Nutmeg Latte"),
            .init(kind: .speech, position: 6, text: "85 ml water."),
            .init(kind: .speech, position: 9, text: "30 g sugar."),
            .init(kind: .speech, position: 10, text: "2 g cloves.")
        ]
        for panel in ["PULSE\nBLEND\nVARIABLE SPEED\nTURBO\nAUTO", "TEMPERATURE\nHEAT\nSET TIME\nWARM\nON/OFF",
                      "SPEED\nBLEND\nMODE • HOT + COLD"] {
            let result = SocialReader.read(source: short, caption: caption, supplemental: shared + [
                .init(kind: .frame, position: 18, text: panel)
            ])
            #expect(result.recipes.map(\.drink.name) == ["Clove Syrup"])
        }
        let spoken = SocialReader.read(source: short, caption: caption, supplemental: shared + [
            .init(kind: .speech, position: 18, text: "Blend until smooth.")
        ])
        #expect(spoken.recipes.map(\.drink.name) == ["Clove Syrup", "Nutmeg Latte"])
    }

    @Test func aDrinkIntroductionCannotTurnARepeatedBatchMethodIntoADrinkRecipe() {
        let caption = "Recipe for Pear Syrup:\n2 cups water\n1 cup pear juice\n1 tsp ground ginger\nSimmer on low heat for 8 minutes, then cool."
        for opening in ["Maple Latte", "Here's my iced coffee!"] {
            let speech = [opening, "Add two cups of water and one cup of pear juice.",
                          "Stir in one teaspoon of ground ginger.", "Simmer for 8 minutes."]
            let blocks = speech.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 4, text: $0.element)
            }
            let post = SocialReader.read(source: short, caption: caption, supplemental: blocks)
            #expect(post.recipes.map(\.drink.name) == ["Pear Syrup"])
            let more = SocialReader.read(source: short, caption: caption, supplemental: blocks + [
                .init(kind: .speech, position: 20, text: "Strain and freeze overnight.")
            ])
            #expect(more.recipes.count == 2)
            #expect(more.recipes.last?.drink.steps.last == "Strain and freeze overnight.")
        }
    }

    @Test func anIndependentRecipeCanBeUppercaseOrNamedAtTheEnd() throws {
        let caption = "Recipe for Maple Latte:\n150 ml milk\n30 ml espresso\n15 ml maple syrup\nStir well."
        for other in ["10 g cocoa powder", "15 ml plum syrup", "17 ml maple syrup"] {
            let ingredients = ["150 ml milk", "30 ml espresso", other]
            let directions = ["Shake over ice."]
            let card = (["Iced Mocha"] + ingredients + directions).joined(separator: "\n").uppercased()
            let late = (ingredients + directions + ["Iced Mocha"]).enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element)
            }
            for blocks in [late, [.init(kind: .frame, position: 9, text: card)]] {
                let result = SocialReader.read(source: short, caption: caption, supplemental: blocks)
                #expect(result.recipes.map { $0.drink.name.lowercased() } == ["maple latte", "iced mocha"])
                let extra = try #require(result.recipes.last)
                #expect(extra.drink.items.map(\.amount) == [150, 30, RecipePortion.parse(other).amount])
                #expect(extra.drink.steps.first?.lowercased().contains("shake") == true)
                #expect(!extra.isCompleteForSocialSave)
            }
        }
    }

    @Test func theSameBlendingTimeDoesNotMeanTheSameInstruction() throws {
        let caption = "Recipe for Honey Foam:\n100 ml milk\n10 g honey\nBlend for 20 seconds."
        let next = "Iced Honey Latte\n100 ml milk\n10 g honey\nBlend with espresso and ice for 20 seconds."
        let result = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .frame, position: 4, text: next)
        ])
        #expect(result.recipes.map(\.drink.name) == ["Honey Foam", "Iced Honey Latte"])
        #expect(result.recipes.last?.drink.steps.first?.contains("espresso and ice") == true)
    }

    @Test func shortSocialFragmentsAreNotEnoughToInventADrink() {
        let ad = ["Vanilla Latte", "12 oz. mug", "Buy now", "Vanilla Latte"]
        #expect(read("Vanilla Latte", slides: ad).recipes.isEmpty)
        #expect(read("Shop our mugs", slides: ["Vanilla Latte\n12 oz mug\n16 oz tumbler"]).recipes.isEmpty)
        #expect(SocialRecipeDrafts.read(source: source, caption: "Barista favorites", evidence: []) == nil)
        let assembled: [SocialEvidence] = [
            .init(kind: .slide, position: 1, text: "1 cup milk"),
            .init(kind: .slide, position: 2, text: "Coffee\nblend"),
            .init(kind: .slide, position: 3, text: "An unrelated title")
        ]
        #expect(SocialPhotoRecipes.read("Vanilla Latte", slides: assembled).isEmpty)
        #expect(SocialPhotoRecipes.read("Vanilla Latte", slides: Array(repeating: assembled[0], count: 12)).isEmpty)
        #expect(SocialRecipeDrafts.read(source: source, caption: String(repeating: "x", count: 8193), evidence: []) == nil)
    }

    @Test func aFlattenedPreparationKeepsItsOwnIngredientsAndMethod() throws {
        let rows = [
            "Spring Garden Tea", "Amber Bloom:", "125 ml water", "12 g jasmine",
            "Steep the jasmine for five minutes.", "For the drink:",
            "1½ tsp Amber Bloom", "150 ml lemonade", "Shake over ice."
        ]
        for separator in ["; ", " • ", "\n"] {
            let result = SocialReader.read(source: source, caption: rows.joined(separator: separator))
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            let batch = try #require(draft.selected.first)
            #expect(batch.name == "Amber Bloom")
            #expect(batch.items.map(\.name) == ["water", "jasmine"])
            #expect(batch.items.map(\.amount) == [125, 12])
            #expect(batch.steps == [rows[4]])
            #expect(draft.drink.steps == [rows[8]])
            #expect(draft.drink.items.map(\.name) == ["Amber Bloom", "lemonade"])
            #expect(draft.drink.items.first?.componentID == batch.id)
            #expect(draft.drink.items.first?.amount == 1.5)
            #expect(draft.drink.items.first?.unit == "tsp")
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func aSpokenIntroductionNamesOnlyTheStatedMeasuredPreparation() throws {
        let serving = "Peach Cold Brew\n15 ml Heather Gold\n100 ml cold brew\nStir gently."
        let instruction = "Mix 30 g sugar with 90 ml peach juice."
        for opening in ["To prepare the Heather Gold, ", "Make the Heather Gold: ", "For my Heather Gold, "] {
            let audio = SocialEvidence(kind: .speech, position: 1, text: opening + instruction)
            let result = SocialReader.read(source: source, caption: serving, supplemental: [audio])
            let draft = try #require(result.recipes.first)
            let batch = try #require(draft.selected.first)
            #expect(batch.name == "Heather Gold")
            #expect(batch.steps == [instruction])
            #expect(batch.items.map(\.amount) == [30, 90])
            #expect(draft.drink.items.map(\.amount) == [15, 100])
            #expect(draft.drink.items.first?.componentID == batch.id)
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func aUniqueDrinkCoverCanNameAnEntireServingOnAnotherTrack() throws {
        let preparation = "Blue Orchard\n200 ml pear juice\n12 g lavender\nSimmer for six minutes."
        let serving = "25 ml Blue Orchard\n2 shots espresso\nStir well."
        for kind in [SocialEvidence.Kind.speech, .frame] {
            let evidence: [SocialEvidence] = [
                .init(kind: kind, position: 2, text: preparation),
                .init(kind: kind == .frame ? .speech : .frame, position: 6, text: serving)
            ]
            let result = SocialReader.read(source: source, caption: "Dawn Espresso", supplemental: evidence)
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            let batch = try #require(draft.selected.first)
            #expect(draft.drink.name == "Dawn Espresso")
            #expect(draft.drink.items.map(\.amount) == [25, 2])
            #expect(batch.items.map(\.amount) == [200, 12])
            #expect(batch.steps == ["Simmer for six minutes."])
            #expect(draft.drink.items.first?.componentID == batch.id)
            #expect(draft.drink.steps == ["Stir well."])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func decorativeSectionsDoNotSupplyMissingValuesOrReplaceQualifiers() {
        let serving = "Elder Tea\n8 ml Orchid Cloud\n140 ml tea\nShake over ice."
        let directions = "Whisk 16 g sugar with 130 ml cream."
        for cue in [
            "To make the Vanilla Orchid Cloud, " + directions,
            "To prepare the Orchid Cloud, whisk the sugar and cream.",
            "To make a sauce, " + directions,
            "Orchid Cloud: 8 ml; 16 g sugar; 130 ml cream; Whisk until fluffy.",
            directions + " Try it with Orchid Cloud."
        ] {
            let result = SocialReader.read(source: source, caption: serving, supplemental: [
                .init(kind: .speech, position: 3, text: cue)
            ])
            #expect(result.recipes.flatMap(\.selected).isEmpty)
        }
        let conflict = SocialReader.read(source: source, caption: serving, supplemental: [
            .init(kind: .frame, position: 1, text: "Orchid Cloud • 130 ml cream • 15 g sugar • Whisk together."),
            .init(kind: .speech, position: 3, text: "To prepare the Orchid Cloud, " + directions)
        ])
        #expect(conflict.recipes.flatMap(\.selected).isEmpty)
        #expect(conflict.recipes.first?.isCompleteForSocialSave == false)
        #expect(conflict.recipes.flatMap(\.warnings).contains { $0.contains("15") && $0.contains("16") })
    }

    @Test func aTitledServingListCanReferenceACompleteBatchWithoutTakingItsSteps() throws {
        let cover = "Bergamot Cold Brew"
        let batch = "Copper Mist\n1 tbsp orange zest\n75 ml water\nSteep for ten minutes."
        let serving = "10 ml Copper Mist\n120 ml coffee"
        let result = SocialReader.read(source: source, caption: cover + "\n" + serving,
                                       supplemental: [.init(kind: .frame, position: 2, text: batch)])
        let draft = try #require(result.recipes.first)
        let preparation = try #require(draft.selected.first)
        #expect(draft.drink.items.map(\.name) == ["Copper Mist", "coffee"])
        #expect(draft.drink.items.first?.componentID == preparation.id)
        #expect(draft.drink.steps.isEmpty)
        #expect(preparation.steps == ["Steep for ten minutes."])
        #expect(!draft.isCompleteForSocialSave)
        #expect(!draft.warnings.isEmpty)

        let incomplete = SocialReader.read(source: source, caption: cover + "\n" + serving,
                                           supplemental: [.init(kind: .frame, position: 2, text:
                                            "Copper Mist\n1 tbsp orange zest\n75 ml water")])
        #expect(incomplete.recipes.flatMap(\.selected).isEmpty)
    }

    @Test func anOpeningTitleCanScopeACompleteServingButALateSuggestionCannot() throws {
        let name = "Iced Night Tea"
        let batch = "Blue Marble\n55 g grapes\n50 ml water\nBlend until smooth."
        let method = "Add 12 ml Blue Marble to 1 cup black tea."
        for time in [0, 24] {
            let result = SocialReader.read(source: source, caption: batch, supplemental: [
                .init(kind: .frame, position: time, text: name),
                .init(kind: .speech, position: 5, text: method)
            ])
            if time == 0 {
                let draft = try #require(result.recipes.first)
                let preparation = try #require(draft.selected.first)
                #expect(draft.drink.name == name)
                #expect(draft.drink.items.map(\.amount) == [12, 1])
                #expect(draft.drink.items.first?.componentID == preparation.id)
                #expect(draft.drink.steps == [method])
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(result.recipes.flatMap(\.selected).isEmpty)
            }
        }
    }

    @Test func anInlineHeadingCannotLinkANewScopeWithoutAStatedBeverageDose() throws {
        let rows = [
            "Brook Latte", "To make Juniper Drift, mix 1 tsp juniper and 2 tbsp honey.",
            "To serve:", "8 ml Juniper Drift", "120 ml milk", "Pour over ice."
        ]
        let result = SocialReader.read(source: source, caption: rows.joined(separator: "\n"))
        let draft = try #require(result.recipes.first)
        let batch = try #require(draft.selected.first)
        #expect(batch.items.map(\.name) == ["juniper", "honey"])
        #expect(batch.steps == ["mix 1 tsp juniper and 2 tbsp honey."])
        #expect(draft.drink.items.map(\.amount) == [8, 120])
        #expect(draft.drink.steps == ["Pour over ice."])
        #expect(!draft.isCompleteForSocialSave)
        for reference in ["Juniper Drift", "1–3 tsp Juniper Drift", "8 ml toasted Juniper Drift"] {
            var changed = rows
            changed[3] = reference
            let uncertain = SocialReader.read(source: source, caption: changed.joined(separator: "\n"))
            #expect(uncertain.recipes.flatMap(\.selected).isEmpty)
        }
    }

    @Test func measuredTargetsInAdditionsPreserveTheRangeAndItsOwnRecipe() throws {
        let base = "Pine Soda\nEarth Swirl\n8 g pine tips\n125 ml water\nSteep, then strain.\nFor the drink:\n"
        let method = "Add ½ tbsp Earth Swirl to 225 ml seltzer."
        let result = SocialReader.read(source: source, caption: base + method)
        let draft = try #require(result.recipes.first)
        let batch = try #require(draft.selected.first)
        #expect(draft.drink.items.map(\.name) == ["Earth Swirl", "seltzer"])
        #expect(draft.drink.items.map(\.amount) == [0.5, 225])
        #expect(draft.drink.steps == [method])
        #expect(batch.items.map(\.amount) == [8, 125])
        #expect(!draft.isCompleteForSocialSave)
        let uncertain = SocialReader.read(source: source, caption: base + "Add 1 to 2 tbsp Earth Swirl to 225 ml seltzer.")
        #expect(uncertain.recipes.flatMap(\.selected).isEmpty)
        // A vessel label next to another amount is not a second dose.
        let ambiguous = (base + method).replacingOccurrences(of: "Earth Swirl", with: "Sea Glass")
        let vessel = SocialReader.read(source: source, caption: ambiguous)
        #expect(vessel.recipes.flatMap(\.selected).isEmpty)
        #expect(!vessel.recipes.flatMap(\.drink.items).contains { $0.name.lowercased().hasSuffix(" to") })
    }

    @Test func aRepeatedDrinkHeadingMayScopeDirectionsForAnOtherwiseMeasuredList() throws {
        let title = "Lime Coffee"
        let caption = title + "\n2 tbsp Bright Veil\n100 ml espresso"
        let batch = "Bright Veil\n12 g zest\n100 ml honey\nBlend well."
        let method = "Stir the Bright Veil and espresso over ice."
        for heading in [title, "Iced Tea"] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: [
                .init(kind: .frame, position: 0, text: batch),
                .init(kind: .speech, position: 3, text: heading + "\n" + method)
            ])
            let draft = try #require(result.recipes.first)
            let preparation = try #require(draft.selected.first)
            #expect(draft.drink.steps == (title == heading ? [method] : []))
            #expect(draft.drink.items.first?.componentID == preparation.id)
            #expect(preparation.steps == ["Blend well."])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func assemblyHeadingsCanRepeatTheCoverAfterATitledPreparation() throws {
        let batch = "For the Orchard Cream:\n90 ml cream | 20 ml pear juice | 5 g sugar\nWhisk until thick."
        let method = "Pour 150 ml tea over ice and top with 25 ml Orchard Cream."
        for (heading, count, separator) in [
            ("To build the Pear Tea", "Serves 2.", "\n"),
            ("To assemble the Pear Tea", "Makes two cups.", " "),
            ("To prepare the tea", "", "\n")
        ] {
            let caption = ["Pear Tea", "A treat for 2.", count, batch, heading + ":" + separator + method,
                           "#afternoon"].joined(separator: "\n")
            let result = SocialReader.read(source: source, caption: caption)
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            let part = try #require(draft.selected.first)
            #expect(draft.drink.name == "Pear Tea")
            #expect(draft.drink.yield == count)
            #expect(draft.drink.items.map(\.name) == ["tea", "Orchard Cream"])
            #expect(draft.drink.items.map(\.amount) == [150, 25])
            #expect(draft.drink.items.last?.componentID == part.id)
            #expect(draft.drink.steps == [method])
            #expect(part.items.map(\.amount) == [90, 20, 5])
            #expect(part.steps == ["Whisk until thick."])
            #expect(!draft.isCompleteForSocialSave)
        }
    }

    @Test func assemblyHeadingsCannotEraseASeparateDrinkOrAPriorDose() {
        let batch = "For the Apricot Cream:\n70 ml cream | 12 g jam\nWhisk until thick."
        let serving = "To assemble the Meadow Mocha:\nPour 115 ml coffee and top with 15 ml Apricot Cream."
        for (opening, expected) in [
            ("Meadow Mocha", 1),
            ("Meadow Mocha\nMakes one mocha with extra cream for tomorrow.", 1),
            ("Meadow Mocha\nMakes ONE Meadow Mocha with enough cream to share.", 1),
            ("Meadow Mocha\nMakes one Willow Mocha with extra cream.", 0),
            ("Meadow Mocha\nMakes one mocha with 85 ml milk.", 0),
            ("Willow Mocha", 0), ("Meadow Mocha\n85 ml milk", 0), ("Meadow Mocha\nStir in the cocoa.", 0)
        ] {
            let caption = [opening, batch, serving].joined(separator: "\n")
            let drafts = SocialRecipeDrafts.read(source: source, caption: caption, evidence: []) ?? []
            #expect(drafts.flatMap(\.selected).count == expected)
        }
    }

    @Test func aBeveragePreparedBeforeAssemblyKeepsItsOwnIngredients() throws {
        let caption = """
        Cypress Tea
        For the Mist Cream:
        95 ml cream | 8 g sugar | 12 ml orange juice
        Whisk until thick.
        To prepare the tea:
        Mix 120 ml water and 6 g leaves.
        Steep for five minutes.
        To build the Cypress Tea:
        Pour 120 ml tea over ice and top with 20 ml Mist Cream.
        """
        let result = SocialReader.read(source: source, caption: caption)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [120, 20])
        #expect(draft.selected.count == 2)
        let tea = try #require(draft.selected.first { $0.id == draft.drink.items.first?.componentID })
        #expect(tea.items.map(\.name) == ["water", "leaves"])
        #expect(tea.steps == ["Mix 120 ml water and 6 g leaves.", "Steep for five minutes."])
        #expect(draft.drink.steps == ["Pour 120 ml tea over ice and top with 20 ml Mist Cream."])
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func aRepeatedLabelDirectionAppliesToTheWholeListWithinOneCard() throws {
        // Change every value and the channel without changing either link.
        for (name, liquid, amount) in [("Saffron Latte", "soy milk", 128), ("Poppy Tea", "plum juice", 73)] {
            let first = "\(amount) ml"
            let layouts = [
                "\(liquid)\n\(first)\nhoney\n½ tsp\nlemon juice\n7 ml",
                "\(liquid) (\(first))\nhoney (½ tsp)\nlemon juice (7 ml)",
                "\(liquid) = \(first)\nhoney = ½ tsp\nlemon juice = 7 ml",
                "\(liquid) \(first), honey ½ tsp, lemon juice 7 ml",
                "\(liquid): \(first), honey: ½ tsp, lemon juice: 7 ml"
            ]
            for layout in layouts {
                let text = "\(name)\nIngredients:\n\(layout)\nStir gently."
                let results = [
                    SocialReader.read(source: short, caption: text),
                    SocialReader.read(source: short, caption: "", supplemental: [.init(kind: .frame, position: 12, text: text)]),
                    read("", slides: [text])
                ]
                for result in results {
                    let draft = try #require(result.recipes.first, "\(layout)")
                    #expect(draft.drink.name == name)
                    #expect(draft.drink.items.map(\.name) == [liquid, "honey", "lemon juice"])
                    #expect(draft.drink.items.map(\.amount) == [Double(amount), 0.5, 7])
                    #expect(draft.drink.items.map(\.unit) == ["ml", "tsp", "ml"])
                    #expect(draft.drink.steps == ["Stir gently."])
                    #expect(!draft.isCompleteForSocialSave)
                }
            }
        }
    }

    @Test func brokenLabelsCannotMoveAQuantityToTheNextIngredient() {
        let fields = ["cocoa", "7 g", "ginger", "2 g", "vanilla", "5 ml", "soy milk", "155 ml"]
        let expected: [String: Double] = ["cocoa": 7, "ginger": 2, "vanilla": 5, "soy milk": 155]
        var groups = fields.indices.map { missing in fields.indices.filter { $0 != missing }.map { fields[$0] } }
        groups.append(["cocoa", "ginger", "vanilla", "soy milk", "7 g", "2 g", "5 ml", "155 ml"])
        groups.append(["cocoa", "7 g", "ginger", "2 g", "250 ml", "vanilla", "5 ml", "soy milk", "155 ml"])
        for group in groups {
            let lines = (["Ginger Mocha"] + group + ["Whisk well."]).joined(separator: "\n")
            let result = SocialReader.read(source: short, caption: lines)
            for recipe in result.recipes {
                #expect(!recipe.isCompleteForSocialSave)
                for item in recipe.drink.items where item.amount != nil {
                    #expect(expected[item.name] == item.amount, "\(group) yielded \(item.name)")
                }
            }
        }
    }

    @Test func separateMeasuresStaySeparateFromPanelsAndReversedDosesKeepTheirDecimalCommas() throws {
        for panel in ["per serving: 30 g\nprotein: 13 g\nsugar: 2 g",
                      "large: 20 oz\nmedium: 16 oz\nsmall: 12 oz",
                      "coffee bag\n375 g\nnet weight\n500 g",
                      "mug (16 oz)\npitcher (18 oz)\nkettle (700 ml)"] {
            let item = "Almond Coffee\n\(panel)\nStir briefly."
            let found = SocialReader.read(source: short, caption: item)
            #expect(found.recipes.flatMap(\.drink.items).allSatisfy { $0.amount == nil })
            #expect(found.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }
        let recipe = "Almond Coffee\nalmond syrup: 12,5 ml, espresso: 35 ml\nStir briefly."
        let draft = try #require(SocialReader.read(source: short, caption: recipe).recipes.first)
        #expect(draft.drink.items.map(\.amount) == [12.5, 35])
        #expect(draft.drink.items.map(\.name) == ["almond syrup", "espresso"])
    }

    @Test func spokenSequencesKeepTheirMeasuresAndDiscardRetractedPhrases() throws {
        for words in ["I started with 80 ml hot tea, followed by 1 tsp sugar and 7 ml pineapple juice.",
                      "Now I pour in 80 ml hot tea along with 1 tsp sugar and then 7 ml pineapple juice."] {
            let cues = ["Citrus Tea", words, "Stir gently."].enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 3, text: $0.element)
            }
            let result = SocialReader.read(source: short, caption: "", supplemental: cues)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.name) == ["hot tea", "sugar", "pineapple juice"])
            #expect(draft.drink.items.map(\.amount) == [80, 1, 7])
        }
        let words = "Lemon Latte\nI started with 1 tsp cocoa but that amount is wrong, followed by 130 ml milk.\nWhisk until smooth."
        let uncertain = SocialReader.read(source: short, caption: words)
        #expect(uncertain.recipes.flatMap(\.drink.items).allSatisfy { !$0.name.contains("wrong") })
        #expect(uncertain.recipes.allSatisfy { !$0.isCompleteForSocialSave })
    }

    @Test func aCosmeticCardCannotSupplyADrinkThroughItsFirstIngredient() {
        let list = "\nground coffee\n6 g\nmilk\n10 ml\nsugar\n3 g\nWhisk until smooth."
        for heading in ["Mocha Lip Scrub", "Latte Body Scrub", "Mocha Hair Mask"] {
            #expect(SocialReader.read(source: short, caption: heading + list).recipes.isEmpty)
        }
    }


    @Test func aCardCanEndAtAPinOrAnIndependentRecipe() throws {
        let body = "Orange Tea\nblack tea\n3 g\norange juice\n90 ml\nhoney\n1 tsp"
        for extra in ["📍 Cafe Birch, Green River", "Cafe: Cafe Birch, Green River", "#teatime"] {
            let result = SocialReader.read(source: short, caption: body + "\n" + extra)
            let recipe = try #require(result.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["black tea", "orange juice", "honey"])
            #expect(recipe.drink.items.map(\.amount) == [3, 90, 1])
        }
        let panel = "Winter Latte\nsmall: 12 oz\nmedium: 16 oz\nlarge: 20 oz"
        let actual = "Nutmeg Tea\n4 g loose tea\n125 ml water\nSteep and strain."
        let result = SocialReader.read(source: short, caption: panel + "\n\n" + actual)
        #expect(result.recipes.map(\.drink.name) == ["Nutmeg Tea"])
        #expect(result.recipes.first?.drink.items.map(\.amount) == [4, 125])
    }

    @Test func anOrphanMeasureCannotShiftOntoAFollowingLabel() {
        let label = "London Fog\nvanilla syrup\n12 ml\noat milk\nSteam and pour."
        let result = SocialReader.read(source: short, caption: label)
        #expect(!result.recipes.flatMap(\.drink.items).contains { $0.name == "oat milk" && $0.amount == 12 })
        let other = "Cold Cocoa\n15 g\ncocoa powder\n150 ml\nalmond milk\nWhisk."
        #expect(SocialReader.read(source: short, caption: other).recipes.first?.drink.items.map(\.amount) == [15, 150])
    }

    @Test func aDifferentExplicitTitleOrAnOmissionCannotAuthorizeTheOriginalRecipe() throws {
        let written = "Garden Latte\n30 ml espresso\n155 ml oat milk\nWhisk until frothy."
        let original = try #require(SocialReader.read(source: short, caption: written).recipes.first)
        #expect(original.isCompleteForSocialSave)
        for message in ["Title: Storm Tea", "Recipe: Coastal Coffee", "Recipe for Heather Tea",
                        "Correction: omit the oat milk.", "Leave out the espresso.", "Use half the milk."] {
            for kind in [SocialEvidence.Kind.speech, .frame, .slide] {
                let extra = SocialEvidence(kind: kind, position: 1, text: message)
                var originalCopy = original
                SocialRecipeDrafts.flagConflicts(in: &originalCopy, evidence: [extra])
                #expect(!originalCopy.isCompleteForSocialSave, "\(message)")
                #expect(originalCopy.drink == original.drink)
                let read = SocialReader.read(source: short, caption: written, supplemental: [extra])
                let eligible = read.recipes.contains(where: \.isCompleteForSocialSave)
                #expect(!eligible, "\(message)")
            }
        }
        for message in ["Title: Garden Latte", "Recipe for the Garden Latte", "No ice needed.",
                        "Make this without a whisk.", "A mug of tea on a table."] {
            var copy = original
            SocialRecipeDrafts.flagConflicts(in: &copy, evidence: [.init(kind: .frame, position: 5, text: message)])
            #expect(copy.isCompleteForSocialSave, "\(message)")
        }
    }

    @Test func alternateMeasurementOrderCannotHideANonFoodWarningOrVetoASeparateCard() {
        for name in ["resin", "glue", "wax flakes"] {
            let list = "Plum Tea\n\(name) (5 g)\nfruit juice (125 ml)\nStir well."
            #expect(SocialReader.read(source: short, caption: list).recipes.isEmpty)
            #expect(SocialReader.rejections("", [.init(kind: .frame, position: 6, text: list)]).recipes)
        }
        let lawful = "Bright Tea\n3 g loose tea\n110 ml hot water\nSteep until strong."
        let side = SocialEvidence(kind: .frame, position: 16, text: "A new hair mask")
        let result = SocialReader.read(source: short, caption: lawful, supplemental: [side])
        #expect(result.recipes.map(\.drink.name) == ["Bright Tea"])
    }

    @Test func oneServingMayStateItsBatchDoseSeparatelyFromTheMeasuredPour() throws {
        let batch = "For the Juniper Cream:\n90 ml cream\n5 g juniper\nWhisk until thick."
        let list = "Harbor Tea\n15 ml Juniper Cream"
        let method = "Pour 160 ml black tea over ice. Top with Juniper Cream."
        for (caption, overlay, voice) in [(batch, list, method), (list, batch, method), (list, method, batch),
                                           (batch, list, "Harbor Tea\nPour 160 ml black tea over ice.")] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: [
                .init(kind: .frame, position: 5, text: overlay),
                .init(kind: .speech, position: 6, text: voice, channel: .spoken)
            ])
            #expect(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            let component = try #require(draft.selected.first)
            #expect(draft.drink.name == "Harbor Tea")
            #expect(draft.drink.items.map(\.name) == ["Juniper Cream", "black tea"])
            #expect(draft.drink.items.map(\.amount) == [15, 160])
            #expect(draft.drink.items.first?.componentID == component.id)
            #expect(draft.drink.steps == (voice.hasPrefix("Harbor") ? ["Pour 160 ml black tea over ice."] :
                ["Pour 160 ml black tea over ice.", "Top with Juniper Cream."]))
            #expect(component.items.map(\.amount) == [90, 5])
            #expect(component.steps == ["Whisk until thick."])
            #expect(!draft.isCompleteForSocialSave)
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            ticket.confirm(.whenReady)
            ticket.minimize()
            let decoded = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
            #expect(decoded.valid && decoded.readyIDs(automatic: true).isEmpty && decoded.draftForConfirmation == nil)
        }
    }

    @Test func aSplitServingNeedsOneSceneAndAnExactUncontestedLink() {
        let batch = "For the Fig Syrup:\n50 g figs\n130 ml water\nSimmer gently."
        let list = "Cliff Coffee\n12 ml Fig Syrup"
        let pour = "Pour 125 ml coffee. Add Fig Syrup."
        let frame = SocialEvidence(kind: .frame, position: 3, text: list)
        let speech = SocialEvidence(kind: .speech, position: 5, text: pour, channel: .spoken)
        func unlinked(_ caption: String, _ extra: [SocialEvidence]) {
            let drafts = SocialRecipeDrafts.read(source: source, caption: caption, evidence: extra) ?? []
            #expect(drafts.flatMap(\.selected).isEmpty)
        }
        for words in ["Pour 125 ml coffee.", "Pour 125 ml coffee. Add Spiced Fig Syrup.",
                      "Trail Coffee\n" + pour, "Pour 125 ml coffee. Add Fig Syrup.\nA new scene",
                      "Pour 1–2 cups coffee. Add Fig Syrup.", pour + " Add Fresh Blossom.",
                      pour + " Serve at our next coffee stop.", "Cliff Coffee\nPour 1 oz tea and 135 ml milk over ice."] {
            unlinked(batch, [frame, .init(kind: .speech, position: 5, text: words)])
        }
        unlinked(batch, [frame, .init(kind: .speech, position: 34, text: pour)])
        unlinked(batch, [frame, speech, .init(kind: .speech, position: 6, text: "Add 25 g Fig Syrup.", channel: .timed)])
        unlinked(batch, [frame, speech, .init(kind: .frame, position: 4, text: "Next stop on this coffee tour")])
        unlinked(batch, [.init(kind: .frame, position: 0, text: list), speech])
        unlinked(batch, [.init(kind: .frame, position: 3, text: "Cliff Coffee\nFig Syrup"), speech])
        unlinked(batch, [.init(kind: .frame, position: 3, text: list + "\n14 g Fig Syrup"), speech])
    }

    @Test func aSinglePourCanUseAnExplicitlyNamedPreparationAcrossTracks() throws {
        let list = "Moon Fizz\n½ tsp Blue Echo"
        let batch = "For the Blue Echo:\n12 g lavender\n110 ml water\nSteep for three minutes."
        let frame = SocialEvidence(kind: .frame, position: 4, text: "Pour 4 oz sparkling water over ice. Add Blue Echo.")
        for caption in [list + "\n" + batch, batch + "\n" + list] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: [frame])
            let draft = try #require(result.recipes.first)
            let part = try #require(draft.selected.first)
            #expect(draft.drink.name == "Moon Fizz")
            #expect(draft.drink.items.map(\.name) == ["Blue Echo", "sparkling water"])
            #expect(draft.drink.items.map(\.amount) == [0.5, 4])
            #expect(draft.drink.items.map(\.unit) == ["tsp", "oz"])
            #expect(draft.drink.items.first?.componentID == part.id)
            #expect(part.items.map(\.amount) == [12, 110])
            #expect(part.steps == ["Steep for three minutes."])
            #expect(!draft.isCompleteForSocialSave)
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func aDoseImmediatelyBeforeTheDrinkHeadingBelongsToTheServing() throws {
        let batch = """
        Quince syrup
        90 ml water
        20 g cane sugar
        35 g quince
        Simmer for 8 minutes.
        Strain and cool.
        """
        let drink = """
        Quince latte
        1 shot espresso
        120 ml oat milk
        Pour over ice.
        """
        let source = "https://www.instagram.com/reel/TestingDose/"
        let command = "Add 15 ml of the quince syrup to a glass."
        for use in ["15 ml quince syrup", command] {
            let result = SocialReader.read(source: source, caption: [batch, use, drink].joined(separator: "\n"))
            try #require(result.recipes.count == 1)
            let draft = try #require(result.recipes.first)
            let syrup = try #require(draft.selected.first)
            #expect(draft.drink.name == "Quince latte")
            #expect(draft.drink.items.map(\.quantity) == ["15 ml", "1 shot", "120 ml"])
            #expect(draft.drink.items.first?.componentID == syrup.id)
            #expect(syrup.items.map(\.quantity) == ["90 ml", "20 g", "35 g"])
            #expect(syrup.steps == ["Simmer for 8 minutes.", "Strain and cool."])
            #expect(draft.drink.steps == (use == command ? [command, "Pour over ice."] : ["Pour over ice."]))
            #expect(!draft.isCompleteForSocialSave)
        }

        let disputed = [batch, "Add 15 ml quince syrup to a glass.", drink, "Stir in 30 ml quince syrup."]
        let result = SocialReader.read(source: source, caption: disputed.joined(separator: "\n"))
        let revised = try #require(result.recipes.first)
        #expect(revised.selected.first?.items.count == 3)
        #expect(revised.warnings.contains { $0.contains("15 ml") && $0.contains("30 ml") })
        #expect(SocialTicket(owner: "guest", source: source, findings: result).draftForConfirmation == nil)

        for uncertain in ["Use 15 ml per glass.", "Heat 15 ml quince syrup.", "Correction: 20 ml quince syrup instead."] {
            let caption = [batch, uncertain, drink].joined(separator: "\n")
            let split = SocialReader.read(source: source, caption: caption)
            #expect(split.recipes.count == 2)
            #expect(split.recipes.allSatisfy { !$0.isCompleteForSocialSave && $0.selected.isEmpty })
        }
    }

    @Test func aMeasuredReferenceCanNameTheOnlyPreparedFoam() throws {
        let media = [
            SocialEvidence(kind: .frame, position: 1, text: """
            How to make the cardamom foam:
            45 ml cream
            10 ml milk
            Whisk until thick.
            """),
            SocialEvidence(kind: .frame, position: 5, text: """
            Cardamom mocha
            1 shot espresso
            140 ml oat milk
            Spoon two tablespoons of this foam on top.
            """)
        ]
        let result = SocialReader.read(source: "https://www.tiktok.com/@generated/video/990010303", caption: "", supplemental: media)
        try #require(result.recipes.count == 1)
        let draft = try #require(result.recipes.first)
        let foam = try #require(draft.selected.first)
        #expect(foam.name.ingredientKey == "cardamom foam")
        #expect(foam.items.map(\.quantity) == ["45 ml", "10 ml"])
        #expect(foam.steps == ["Whisk until thick."])
        #expect(draft.drink.items.last?.quantity == "2 tablespoons")
        #expect(draft.drink.items.last?.componentID == foam.id)
        #expect(draft.drink.steps == ["Spoon two tablespoons of this foam on top."])
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func separatePreparationCardsRequireReviewOnlyForRelatedServings() throws {
        let source = "https://www.instagram.com/reel/TestingSeparate/"
        let caption = """
        Recipe: Pear syrup
        60 g pear
        90 ml water
        Simmer for 5 minutes.
        Drink: Meadow latte
        1 shot espresso
        110 ml milk
        Pour over ice.
        """
        for use in ["Stir in 15 ml pear syrup.", "Stir in the pear syrup."] {
            let result = SocialReader.read(source: source, caption: caption + "\n" + use)
            #expect(result.recipes.map(\.drink.name) == ["Pear syrup", "Meadow latte"])
            #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
            if !use.contains("15") {
                #expect(result.recipes.last?.drink.items.compactMap(\.amount) == [1, 110])
            }
        }
        let independent = caption.replacingOccurrences(of: "Pour over ice.", with: "15 ml apple syrup\nPour over ice.")
        let separate = SocialReader.read(source: source, caption: independent)
        #expect(separate.recipes.count == 2)
        #expect(separate.recipes.allSatisfy { $0.isCompleteForSocialSave })
        #expect(separate.recipes.last?.drink.items.last?.quantity == "15 ml")
        #expect(separate.recipes.allSatisfy { $0.selected.isEmpty })
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func drinkCardsCanDescribeDependentPreparations() throws {
        let source = "https://www.instagram.com/reel/OrchardSample/"
        let tea = """
        Recipe: Orchard tea
        6 g tea leaves
        240 ml hot water
        Steep for 5 minutes.
        Strain and cool.
        """
        let latte = """
        Drink: Honey latte
        2 shots espresso
        130 ml oat milk
        """
        let third = """
        Drink: Indigo mocha
        2 shots espresso
        100 ml milk
        Stir over ice.
        """
        for use in ["40 ml Orchard tea\nPour over ice.", "40 ml of this batch\nPour over ice.",
                    "35 ml the tea above\nStir briefly.",
                    "15 ml blend\nPour over ice.", "Pour over ice.\nAdd the tea."] {
            let result = SocialReader.read(source: source, caption: [tea, latte, use, third].joined(separator: "\n"))
            try #require(result.recipes.count == 3)
            #expect(result.recipes.allSatisfy { !$0.asComponent && $0.selected.isEmpty })
            #expect(result.recipes.map(\.isCompleteForSocialSave) == [false, false, true])
            #expect(result.recipes[0].drink.steps == ["Steep for 5 minutes.", "Strain and cool."])
            #expect(result.recipes[1].drink.items.count == (use.first?.isNumber == true ? 3 : 2))
        }
        let misplaced = [third, "20 ml homemade blend", latte, "Pour over ice."].joined(separator: "\n")
        let split = SocialReader.read(source: source, caption: misplaced)
        #expect(split.recipes.map(\.isCompleteForSocialSave) == [false, false])

        let ordinary = [tea, latte, "Pour 130 ml milk over ice.", third].joined(separator: "\n")
        let independent = SocialReader.read(source: source, caption: ordinary)
        #expect(independent.recipes.map(\.isCompleteForSocialSave) == [true, true, true])
        let leaves = [tea, latte, "2 g tea leaves", "Add the tea leaves."].joined(separator: "\n")
        let local = SocialReader.read(source: source, caption: leaves)
        #expect(local.recipes.map(\.isCompleteForSocialSave) == [true, true])

        let correction = ordinary.replacingOccurrences(of: "Pour 130 ml milk", with: "Pour 155 ml oat milk")
        let disputed = SocialReader.read(source: source, caption: correction)
        #expect(disputed.recipes.map(\.isCompleteForSocialSave) == [true, false, true])
    }

    @Test func finishedBatchCannotAbsorbServingMeasurementsAsSteps() throws {
        let source = "https://www.tiktok.com/@generated/video/990013579"
        let recipe = """
        Autumn spice mix
        16 g cinnamon
        8 g clove
        Stir until blended.
        """
        let standalone = SocialReader.read(source: source, caption: recipe)
        #expect(standalone.recipes.first?.isCompleteForSocialSave == true)
        for use in ["2 tsp autumn spice mix\n160 ml milk\n2 shots espresso\nStir over ice.",
                    "Stir in 2 tsp autumn spice mix.", "160 ml milk\n2 shots espresso\nStir over ice."] {
            let result = SocialReader.read(source: source, caption: recipe + "\nAssembly:\n" + use)
            let batch = try #require(result.recipes.first)
            #expect(batch.drink.items.map(\.quantity) == ["16 g", "8 g"])
            #expect(batch.drink.steps.first == "Stir until blended.")
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func earlierMeasuredCardCompletesTheSameUntouchedNarratedDrink() throws {
        let source = "https://www.instagram.com/reel/LakeGlass/"
        let link = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: link, original: source,
            resolved: "https://www.instagram.com/leaf/reel/LakeGlass"))
        let title = "Pear Black Tea"
        let card = SocialEvidence(kind: .frame, position: 1, text: title + "\n180 ml black tea\n18 ml pear juice")
        for channel in [SocialEvidence.Channel.timed, .spoken] {
            let audio = [SocialEvidence(kind: .speech, position: 3, text: "Combine 7 ml maple syrup with 30 ml oat milk.", channel: channel),
                         SocialEvidence(kind: .speech, position: 6, text: "Stir together and serve.", channel: channel)]
            func read(_ blocks: [SocialEvidence]) -> SocialFindings {
                var found = SocialReader.read(source: source, caption: title, supplemental: blocks)
                found.credit = credit
                return found
            }
            var early = read(audio)
            early.awaitingMedia = true
            let full = read([card] + audio)
            let original = try #require(early.recipes.first)
            try #require(original.drink.items.map(\.amount) == [7, 30])
            try #require(full.recipes.first?.drink.items.map(\.amount) == [180, 18, 7, 30])
            let first = SocialTicket(owner: "guest", source: source, findings: early)
            var sheet = first
            sheet.checkVideo(.init(findings: full, stage: .video), against: first)
            var queued = first
            queued.saveWhenReady(continuing: first)
            queued.minimize()
            queued = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(queued))
            try #require(queued.valid && queued.media == .preview)
            queued.finishPost(full)
            let retry = queued
            queued.finishPost(full)
            #expect(queued.findings == retry.findings)
            for ticket in [sheet, queued] {
                let recipe = try #require(ticket.findings.recipes.first)
                #expect(ticket.findings.recipes.count == 1 && recipe.id == original.id && recipe.drink.id == original.drink.id)
                #expect(recipe.drink.items.map(\.amount) == [180, 18, 7, 30])
                #expect(recipe.drink.items.suffix(2).map(\.id) == original.drink.items.map(\.id))
                #expect(recipe.drink.steps == original.drink.steps)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                #expect(!recipe.warnings.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func spokenIngredientListAndMethodCanBeDifferentCues() throws {
        let source = "https://www.instagram.com/reel/BloomDrink/"
        let link = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: link, original: source,
            resolved: "https://www.instagram.com/leaf/reel/BloomDrink"))
        let title = "Honey Matcha"
        let card = SocialEvidence(kind: .frame, position: 2, text: title + "\n4 g matcha\n9 ml honey")
        for phrase in ["You'll need 45 ml water and 90 ml almond milk.", "Add ice and then 90 ml almond milk."] {
            let voice = [SocialEvidence(kind: .speech, position: 5, text: phrase),
                         SocialEvidence(kind: .speech, position: 8, text: "Whisk together and serve.")]
            var initial = SocialReader.read(source: source, caption: title, supplemental: voice)
            var full = SocialReader.read(source: source, caption: title, supplemental: [card] + voice)
            initial.credit = credit
            initial.awaitingMedia = true
            full.credit = credit
            let preview = try #require(initial.recipes.first)
            let first = SocialTicket(owner: "guest", source: source, findings: initial)
            var live = first
            live.checkVideo(.init(findings: full, stage: .video), against: first)
            let recipe = try #require(live.findings.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["matcha", "honey"] + preview.drink.items.map(\.name))
            #expect(recipe.drink.items.map(\.amount) == [4, 9] + preview.drink.items.map(\.amount))
            #expect(recipe.drink.steps == preview.drink.steps)
            #expect(live.readyIDs(automatic: true).isEmpty && live.draftForConfirmation == nil)
        }
    }

    @Test func earlierCardMustBelongToOneUninterruptedServing() throws {
        let title = "Mint Iced Tea"
        let card = title + "\n180 ml black tea\n7 ml mint syrup"
        let phrase = "Mix 8 ml honey with 30 ml almond milk."
        let method = "Stir everything together."
        func read(_ card: String, _ audio: String, _ time: Int = 3,
                  extra: [SocialEvidence] = []) -> SocialFindings {
            SocialReader.read(source: "https://www.instagram.com/reel/TallGlass/", caption: title, supplemental: [
                .init(kind: .frame, position: 2, text: card),
                .init(kind: .speech, position: time, text: audio, channel: .timed),
                .init(kind: .speech, position: time + 2, text: method, channel: .timed)
            ] + extra)
        }
        try #require(read(card, phrase).earlierCardItems?.map(\.amount) == [180, 7])
        for other in [
            read(card, phrase, 60), read(card, phrase, 0), read("Mint Coffee\n180 ml black tea\n7 ml mint syrup", phrase),
            read(card + "\n20 ml honey", phrase), read(card + "\n12 ml milk", phrase),
            read(card + "\n90 ml black tea", phrase), read(card + "\n1 shot espresso", "Add 2 shots espresso and 20 ml honey."),
            read(card, "For my friend, " + phrase), read(card, "For the second batch, " + phrase),
            read(card, "Make the topping. " + phrase), read(card, "Use the honey instead of the syrup. " + phrase),
            read(card, phrase, extra: [.init(kind: .frame, position: 4, text: "For another tea\n2 cups water")]),
            read(card, phrase, extra: [.init(kind: .speech, position: 4, text: "Use 18 ml honey.", channel: .spoken)])
        ] {
            #expect(other.earlierCardItems == nil)
        }
    }

    @Test func anEarlierCardCannotReplaceADecisionOrAChangedReading() throws {
        let source = "https://www.instagram.com/reel/QuietGlass/"
        let link = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: link, original: source,
            resolved: "https://www.instagram.com/leaf/reel/QuietGlass"))
        let title = "Apricot Tea"
        let voice = SocialEvidence(kind: .speech, position: 3, text: "Mix 8 ml honey with 22 ml oat milk.")
        let card = SocialEvidence(kind: .frame, position: 1, text: title + "\n1 cup oolong tea\n20 ml apricot juice")
        var early = SocialReader.read(source: source, caption: title, supplemental: [voice])
        var full = SocialReader.read(source: source, caption: title, supplemental: [card, voice])
        early.credit = credit
        early.awaitingMedia = true
        full.credit = credit
        let original = try #require(early.recipes.first)
        try #require(full.earlierCardItems?.count == 2)
        let first = SocialTicket(owner: "guest", source: source, findings: early)
        let reopened = try JSONDecoder().decode(SocialFindings.self, from: JSONEncoder().encode(full))
        var visibleOnly = full
        visibleOnly.earlierCardItems = nil
        #expect(reopened == visibleOnly)
        var saved = SocialTicket(owner: "guest", source: source, findings: full)
        saved.confirm(.review)
        saved.minimize()
        #expect(saved.findings.earlierCardItems == nil)
        let restored = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(saved))
        #expect(saved == restored && restored.valid)
        for change in ["editor", "owner", "edited", "excluded", "reviewed", "action", "revision", "partial"] {
            var sheet = first
            switch change {
            case "owner": sheet = SocialTicket(owner: "other", source: source, findings: early, id: first.id)
            case "edited": sheet.findings.recipes[0].drink.items[0].amount = 19
            case "excluded": sheet.excluded.insert(original.id)
            case "reviewed": sheet.reviewed.insert(original.id)
            case "action": sheet.confirm(.review)
            case "revision": sheet.revision += 1
            default: break
            }
            let shown = sheet.findings.recipes
            sheet.checkVideo(.init(findings: full, stage: change == "partial" ? .partial : .video),
                             against: first, keepRecipeCard: change == "editor")
            #expect(sheet.findings.recipes.map(\.drink) == shown.map(\.drink), "\(change)")
        }
        for change in ["prior dose", "added dose", "method", "second serving", "reordered", "linked",
                       "another creator", "another source", "incomplete", "reopened", "disputed", "batch"] {
            var other = full
            switch change {
            case "prior dose": other.recipes[0].drink.items[2].amount = 11
            case "added dose": other.recipes[0].drink.items[0].amount = 3
            case "method": other.recipes[0].drink.steps = ["Whisk."]
            case "second serving": other.recipes[0].drink.yield = "Two servings"
            case "reordered": other.recipes[0].drink.items.swapAt(0, 1)
            case "linked": other.recipes[0].drink.items[3].savedVersionID = UUID()
            case "another creator": other.recipes[0].creator = "@other"
            case "another source": other.recipes[0].source = "https://www.instagram.com/reel/AnotherCup/"
            case "incomplete": other.incomplete = true
            case "reopened": other = reopened
            case "disputed": other.recipes[0].warn("One quantity is disputed.")
            case "batch": other.recipes[0].asComponent = true
            default: break
            }
            var sheet = first
            sheet.checkVideo(.init(findings: other, stage: .video), against: first)
            var queued = first
            queued.saveWhenReady(continuing: first)
            queued.finishPost(other)
            for item in [sheet, queued] {
                #expect(item.findings.recipes.first?.drink == original.drink, "\(change)")
                #expect(item.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aSecondListMustIdentifyTheSameServingBeforeAddingAMeasure() throws {
        let source = "https://www.instagram.com/reel/SpringGlass/"
        let request = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: request, original: source,
            resolved: "https://www.instagram.com/flowers/reel/SpringGlass"))
        let caption = "Rose iced tea\nCombine 100 ml green tea and 25 ml lemon juice. Stir over ice."
        func read(_ list: [String], gap: Bool = false, voice: String = "") -> SocialFindings {
            var cards = list.enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset * (gap ? 40 : 4), text: $0.element)
            }
            if !voice.isEmpty { cards.append(SocialEvidence(kind: .speech, position: 5, text: voice)) }
            var value = SocialReader.read(source: source, caption: caption, supplemental: cards)
            value.credit = credit
            return value
        }
        let rows = ["ROSE ICED TEA", "1 tsp rose water", "25 milliliters lemon juice"]
        var early = read([])
        early.awaitingMedia = true
        let before = SocialTicket(owner: "guest", source: source, findings: early)
        let final = read(rows)
        var current = before
        current.checkVideo(.init(findings: final, stage: .video), against: before)
        var saved = before
        saved.saveWhenReady(continuing: before)
        try #require(saved.media == .preview)
        saved.finishPost(final)
        try #require(before.findings.recipes.first?.drink.items.map(\.amount) == [100, 25])
        for item in [SocialTicket(owner: "guest", source: source, findings: final), current, saved] {
            let draft = try #require(item.findings.recipes.first)
            #expect(draft.drink.items.map(\.quantity) == ["100 ml", "25 ml", "1 tsp"])
            #expect(draft.drink.items.last?.name == "rose water")
            #expect(item.draftForConfirmation == nil && item.captionForConfirmation == nil)
            #expect(item.readyIDs(automatic: true).isEmpty)
        }
        var edited = before
        edited.findings.recipes[0].drink.items[0].amount = 60
        edited.checkVideo(.init(findings: final, stage: .video), against: before)
        #expect(edited.findings.recipes[0].drink.items.map(\.amount) == [60, 25])
        var open = before
        open.checkVideo(.init(findings: final, stage: .frames), against: before, keepRecipeCard: true)
        #expect(open.findings.recipes.first?.drink.items == early.recipes.first?.drink.items)
        #expect(open.draftForConfirmation == nil)
        let whole = rows + ["100 ml green tea"]
        for operation in ["Skip the cream.", "This serving has no cream.", "Don’t add cream."] {
            let notes = caption + "\n" + operation
            let cards = [rows[0], "100 ml green tea", "2 tsp rose cream", rows[2]].enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset * 3 + 1, text: $0.element)
            }
            let checked = SocialReader.read(source: source, caption: notes, supplemental: cards)
            #expect(checked.recipes.first?.drink.items.map(\.amount) == [100, 25])
            #expect(checked.recipes.first?.drink.hasMethod == true)
        }
        for other in [
            read(rows, gap: true),
            read([rows[0], "20 g rose fertilizer", rows[2]]),
            read([rows[0], "10 ml rose body cream", rows[2]]),
            read(whole + ["30 g rose hair butter"]),
            read(whole, voice: "The rose water is for my pastry dough."),
            read(whole, voice: "I only used the tea and juice."),
            read([rows[0], rows[2], rows[0], rows[1]]),
            read(whole, voice: "We left out the rose water."),
            read(whole, voice: "The rose water is for a separate drink."),
            read(whole, voice: "Use 3 tsp rose water instead."),
            read(whole, voice: "It is two teaspoons of rose water."),
            read(["ROSE ICED MILK", rows[1], rows[2]]),
            read([rows[0], rows[1], "30 ml lemon juice"]),
            read([rows[0], rows[1], "50 ml apricot juice"]),
            read([rows[0], rows[2], "Another variation", rows[1]]),
            read([rows[0], rows[2], "2 tsp rose water", rows[1]])
        ] {
            #expect(other.recipes.first?.drink.items.map(\.amount) == [100, 25])
        }
    }

    @Test func aMeasuredUseCanNameTheSamePreparationAsTheNarratorAndCards() throws {
        let source = "https://www.instagram.com/reel/WinterKitchen/"
        let caption = "Pear chai\nCombine 3 oz tea with 90 ml almond milk and 12 g pear preserve made in advance. Serve cold."
        let frameRows = ["PEAR PRESERVE", "140 g pears", "20 grams honey"]
        let voice = ["Prepare the pear preserve first.", "Measure 140 grams pears.", "Add twenty grams honey.", "Bake until soft."]
        func read(_ rows: [String], _ audio: [String], serving: String = caption) -> SocialFindings {
            let frames = rows.enumerated().map { SocialEvidence(kind: .frame, position: 2 + 6 * $0.offset, text: $0.element) }
            let speech = audio.enumerated().map { SocialEvidence(kind: .speech, position: 2 + 6 * $0.offset, text: $0.element) }
            return SocialReader.read(source: source, caption: serving, supplemental: frames + speech)
        }
        for ingredient in ["pear preserve made in advance", "pear preserve", "the homemade pear preserve",
                           "pear preserve from yesterday", "pear preserve from our previous batch"] {
            let text = caption.replacingOccurrences(of: "pear preserve made in advance", with: ingredient)
            let result = read(frameRows, voice, serving: text)
            let draft = try #require(result.recipes.first)
            #expect(result.recipes.count == 1)
            #expect(draft.drink.items.map(\.amount) == [3, 90, 12])
            #expect(draft.drink.steps.first?.contains(ingredient) == true)
            let batch = try #require(draft.selected.first, "\(ingredient)")
            #expect(batch.name.ingredientKey == "pear preserve")
            #expect(batch.items.map(\.amount) == [140, 20])
            #expect(batch.steps.last == "Bake until soft.")
            #expect(draft.drink.items.last?.componentID == batch.id)
            #expect(!draft.isCompleteForSocialSave)
            let ticket = SocialTicket(owner: "guest", source: source, findings: result)
            if ingredient.contains("made in") || ingredient.contains("from") {
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            }
        }
        for change in ["Measure 40 grams pears.", "Never use 140 grams pears."] {
            var changed = voice
            changed[1] = change
            let dispute = read(frameRows, changed)
            #expect(dispute.recipes.first?.selected.isEmpty == true)
            let ticket = SocialTicket(owner: "guest", source: source, findings: dispute)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        }
        for product in ["pear preserve from the shop", "pear preserve with cloves", "peach preserve",
                        "pear preserve from my cousin", "pear preserve from our baker"] {
            let text = caption.replacingOccurrences(of: "pear preserve made in advance", with: product)
            let different = read(frameRows, voice, serving: text)
            #expect(different.recipes.first?.selected.isEmpty == true)
        }
        for remark in ["In the previous batch I used 90 g salt.", "The second serving takes 50 ml oil."] {
            let result = read([], [], serving: caption + " " + remark)
            #expect(result.recipes.first?.drink.items.map(\.amount) == [3, 90, 12])
        }
        // A share can display the written serving before media is ready.
        let request = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: request, original: source,
            resolved: "https://www.instagram.com/orchard/reel/WinterKitchen"))
        var initial = read([], [])
        initial.credit = credit
        initial.awaitingMedia = true
        var complete = read(frameRows, voice)
        complete.credit = credit
        let first = SocialTicket(owner: "guest", source: source, findings: initial)
        var live = first
        live.checkVideo(.init(findings: complete, stage: .video), against: first)
        let drink = try #require(live.findings.recipes.first)
        #expect(drink.id == first.findings.recipes.first?.id)
        #expect(drink.drink.items.map(\.amount) == [3, 90, 12])
        #expect(drink.drink.steps.first?.contains("pear preserve made in advance") == true)
        #expect(drink.selected.first?.items.map(\.amount) == [140, 20])
        #expect(live.draftForConfirmation == nil && live.captionForConfirmation == nil)
        var pending = first
        pending.saveWhenReady(continuing: first)
        try #require(pending.media == .preview)
        pending.finishPost(complete)
        #expect(pending.findings.recipes.first?.selected.first?.items.map(\.amount) == [140, 20])
        #expect(pending.readyIDs(automatic: true).isEmpty)
        var editor = first
        editor.checkVideo(.init(findings: complete, stage: .video), against: first, keepRecipeCard: true)
        #expect(editor.findings.recipes.first?.drink == initial.recipes.first?.drink)
        #expect(editor.findings.recipes.first?.components.isEmpty == true)
        for aside in ["Do not use this batch.", "This is a different version."] {
            let other = read(frameRows, voice + [aside])
            #expect(other.recipes.first?.selected.isEmpty == true)
            #expect(SocialTicket(owner: "guest", source: source, findings: other).draftForConfirmation == nil)
        }
        let continuous = ["Pear preserve Measure 140 grams pears."] + voice.dropFirst(2)
        let spoken = read(frameRows, Array(continuous))
        #expect(spoken.recipes.first?.selected.first?.items.map(\.amount) == [140, 20])
        let unrelated = read(frameRows, ["A tart Measure 140 grams pears."] + voice.dropFirst(2))
        #expect(unrelated.recipes.first?.selected.isEmpty == true)
        var edited = first
        edited.findings.recipes[0].drink.items[2].amount = 33
        edited.checkVideo(.init(findings: complete, stage: .video), against: first)
        #expect(edited.findings.recipes[0].selected.isEmpty)
        #expect(edited.findings.recipes[0].drink.items.last?.amount == 33)
    }

    @Test func aPreparationHeadingCannotBecomeAnIngredientInAnotherCard() throws {
        let source = "https://www.instagram.com/reel/AutumnExample/"
        let method = """
        180 ml spring water
        75 g cane sugar
        5 mint leaves
        Simmer until fragrant.
        """
        let serving = """
        Field latte:
        10 ml mint cordial
        2 shots espresso
        140 ml almond milk
        Stir well.
        """
        let batch = "Coffee\n\nMint cordial:\n" + method
        let post = [batch, serving].joined(separator: "\n\n")
        let result = SocialReader.read(source: source, caption: post)
        try #require(result.recipes.count == 1)
        let glass = result.recipes[0]
        let part = try #require(glass.selected.first)
        #expect(glass.drink.name == "Field latte")
        #expect(glass.drink.items.map(\.quantity) == ["10 ml", "2 shots", "140 ml"])
        #expect(part.name == "Mint cordial")
        #expect(part.items.map(\.name) == ["spring water", "cane sugar", "mint leaves"])
        #expect(part.items.map(\.quantity) == ["180 ml", "75 g", "5"])
        #expect(part.steps == ["Simmer until fragrant."])
        #expect(glass.drink.items.map(\.componentID) == [part.id, nil, nil])
        #expect(!glass.warnings.isEmpty && !glass.isCompleteForSocialSave)
        #expect(result.captionRecipe == nil && result.draftSource == nil)
        var again = result
        SocialRecipeDrafts.checkReadings(in: &again, evidence: [])
        #expect(again == result)

        let conflict = "Rose iced tea\n\nMint cordial:\n" + method
        for text in [
            [serving, conflict], [conflict, serving], [conflict, serving.replacingOccurrences(of: "mint cordial", with: "the cordial")],
            [conflict.replacingOccurrences(of: "cordial:", with: "cordial"), serving],
            [batch, serving, serving.replacingOccurrences(of: "Field", with: "Brook")]
        ] {
            let findings = SocialReader.read(source: source, caption: text.joined(separator: "\n\n"))
            #expect(!findings.recipes.isEmpty)
            var ticket = SocialTicket(owner: "guest", source: source, findings: findings)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
            #expect(findings.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }

        let other = "Mint tea\nMint cordial\n130 ml hot water\n5 g tea leaves\nStir together."
        let ordinary = SocialReader.read(source: source, caption: other + "\n\n" + serving)
        #expect(ordinary.recipes.count == 2)
        #expect(ordinary.recipes.allSatisfy { $0.components.isEmpty })
        #expect(ordinary.recipes.last?.isCompleteForSocialSave == true)

        let finished = "Chestnut tea\nMaple syrup:\n30 ml espresso\n80 ml oat milk\nStir and serve."
        let shared = serving.replacingOccurrences(of: "mint cordial", with: "maple syrup")
        let separate = SocialReader.read(source: source, caption: finished + "\n\n" + shared)
        #expect(separate.recipes.count == 2)
        #expect(separate.recipes.last?.isCompleteForSocialSave == true)
        let reversed = shared + "\n\n" + batch.replacingOccurrences(of: "Mint cordial", with: "Maple syrup")
        let uncertain = SocialReader.read(source: source, caption: reversed)
        #expect(uncertain.recipes.count == 1)
        #expect(uncertain.recipes.first?.selected.first?.items.count == 3)
        #expect(uncertain.recipes.first?.isCompleteForSocialSave == false)

        let cards = [SocialEvidence(kind: .frame, position: 0, text: batch),
                     SocialEvidence(kind: .frame, position: 3, text: serving)]
        let images = SocialReader.read(source: source, caption: "", supplemental: cards)
        #expect(images.recipes.count == 1)
        #expect(images.recipes.first?.selected.first?.name == "Mint cordial")
        #expect(images.recipes.first?.isCompleteForSocialSave == false)
        #expect(images.draftSource == nil)
        let missing = [SocialEvidence(kind: .slide, position: 1, text: batch),
                       SocialEvidence(kind: .slide, position: 3, text: serving)]
        let gap = SocialReader.read(source: source, caption: "", supplemental: missing)
        #expect(gap.recipes.allSatisfy { $0.components.isEmpty && !$0.isCompleteForSocialSave })
    }

    @Test func measuredPreparationKeepsRestingStepsAcrossVisualCards() throws {
        let source = "https://www.tiktok.com/@demo/video/500"
        let preparation = """
        Autumn mornings
        Strawberry concentrate:
        Ingredients:
        160 ml water
        100 g berries
        Method:
        Heat gently.
        """
        let glass = """
        Garden tonic
        Ingredients:
        75 ml tonic water
        1 shot espresso
        12 ml strawberry concentrate
        Instructions:
        Combine over ice.
        """
        for step in ["Let it cool.", "Allow to stand for two minutes.", "Set the mixture aside.",
                     "Leave until cold.", "Rest for 7 minutes.", "Wait 30 seconds."] {
            let batch = preparation + "\n" + step
            for cards in [
                [SocialEvidence(kind: .frame, position: 0, text: batch + "\n\n" + glass)],
                [.init(kind: .slide, position: 1, text: batch), .init(kind: .slide, position: 2, text: glass)]
            ] {
                let result = SocialReader.read(source: source, caption: "", supplemental: cards)
                let drink = try #require(result.recipes.first)
                let component = try #require(drink.selected.first)
                #expect(result.recipes.count == 1 && !drink.isCompleteForSocialSave)
                #expect(drink.drink.items.map(\.quantity) == ["75 ml", "1 shot", "12 ml"])
                #expect(drink.drink.items.last?.componentID == component.id)
                #expect(component.items.map(\.quantity) == ["160 ml", "100 g"])
                #expect(component.steps == ["Heat gently.", step])
                #expect(drink.drink.steps == ["Combine over ice."])
            }
        }
        for aside in ["Leave a comment.", "Let me know.", "Set your location.", "Rest of the recipe below.",
                      "Allow notifications.", "Wait for my next recipe.", "Set aside a table."] {
            #expect(!SocialRecipeDrafts.isInstruction(aside))
        }
    }

    @Test func interruptedCardsKeepTheirOwnListsAndRequireReview() throws {
        let source = "https://www.tiktok.com/@demo/photo/922"
        let batch = "Cozy drinks\nGinger syrup:\nIngredients:\n45 ml water\n25 g sugar\n3 g ginger\nMethod:\nHeat gently."
        let serving = "North latte\nIngredients:\n2 shots espresso\n90 ml milk\n12 ml ginger syrup\nMethod:\nStir over ice."
        let gap = [SocialEvidence(kind: .slide, position: 1, text: batch),
                   SocialEvidence(kind: .slide, position: 2, text: ""),
                   SocialEvidence(kind: .slide, position: 3, text: serving)]
        let cut = [SocialEvidence(kind: .frame, position: 2, text: serving),
                   SocialEvidence(kind: .frame, position: 48, text: batch)]
        for blocks in [gap, [gap[0], gap[2]], cut] {
            let result = SocialReader.read(source: source, caption: "", supplemental: blocks)
            let glass = try #require(result.recipes.first { !$0.asComponent })
            let preparation = try #require(result.recipes.first { $0.asComponent })
            #expect(result.recipes.count == 2)
            #expect(glass.drink.items.map(\.quantity) == ["2 shots", "90 ml", "12 ml"])
            #expect(glass.drink.steps == ["Stir over ice."])
            #expect(preparation.drink.name.placeWords == "ginger syrup")
            #expect(preparation.drink.items.map(\.quantity) == ["45 ml", "25 g", "3 g"])
            #expect(preparation.drink.steps == ["Heat gently."])
            #expect(result.recipes.allSatisfy { $0.components.isEmpty && !$0.isCompleteForSocialSave })
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        let partial = [gap[0], gap[1], SocialEvidence(kind: .slide, position: 3, text: "12 ml ginger syrup")]
        let fragment = SocialReader.read(source: source, caption: "", supplemental: partial)
        #expect(fragment.recipes.allSatisfy { $0.components.isEmpty && !$0.isCompleteForSocialSave })
        let adjacent = SocialReader.read(source: source, caption: "", supplemental: [
            gap[0], .init(kind: .slide, position: 2, text: serving)
        ])
        #expect(adjacent.recipes.count == 1 && adjacent.recipes.first?.selected.count == 1)
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func repeatedLooseListKeepsOnlyTheWrittenDosesForReview() throws {
        let measured = "154 ml oat milk\n2 shots espresso\n16 ml pear syrup"
        let repeated = "about 154 ml oat milk\nsome espresso\na drizzle of pear syrup"
        let method = "Stir over ice."
        for kind: SocialEvidence.Kind? in [nil, .speech, .frame, .slide] {
            let text = "Pear Latte\n" + measured
            let rest = repeated + "\n" + method
            let media = kind.map { [SocialEvidence(kind: $0, position: 1, text: rest)] } ?? []
            let read = SocialReader.read(source: source, caption: media.isEmpty ? text + "\n" + rest : text,
                                         supplemental: media)
            let recipe = try #require(read.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["oat milk", "espresso", "pear syrup"])
            #expect(recipe.drink.items.map(\.quantity) == ["154 ml", "2 shots", "16 ml"])
            #expect(recipe.drink.steps == [method])
            #expect(!recipe.isCompleteForSocialSave)
            if !media.isEmpty { #expect(recipe.warnings.contains(SocialRecipeDrafts.mediaWarning)) }
        }
    }

    @Test func earlierSpokenEstimateCannotDisplaceAnExactCardDoseOrClearItsWarning() throws {
        for estimate in ["roughly 130 ml", "about 1,000 ml"] {
            let read = SocialReader.read(source: source, caption: "Linden Latte", supplemental: [
                .init(kind: .speech, position: 1, text: "Pour \(estimate) milk. Stir over ice."),
                .init(kind: .frame, position: 2, text: "126 ml milk\n2 shots espresso\n18 g honey")
            ])
            let recipe = try #require(read.recipes.first)
            #expect(recipe.drink.items.map(\.quantity) == ["126 ml", "2 shots", "18 g"])
            #expect(recipe.drink.steps.first == "Pour \(estimate) milk.")
            #expect(recipe.warnings.contains { $0.contains(estimate) && $0.contains("126 ml") })
            if estimate.contains(",") { #expect(recipe.warnings.contains(SocialRecipeDrafts.separatorWarning)) }
            #expect(!recipe.isCompleteForSocialSave)
        }
        let caption = "Linden Latte\nabout 126 ml milk\n2 shots espresso\n18 g honey\nPour 126 ml milk. Stir well."
        let recipe = try #require(SocialReader.read(source: source, caption: caption).recipes.first)
        #expect(recipe.drink.items.first?.quantity == "126 ml")
        #expect(recipe.drink.steps == ["Pour 126 ml milk.", "Stir well."])
    }

    @Test func repeatedLabelsStayLocalAndNeverCollapseSplitDosesOrAlternatives() throws {
        let batch = RecipePart(name: "Plum syrup", items: [.parse("100 g sugar"), .parse("80 ml water"),
                                                           .init(name: "milk")], steps: ["Simmer until thick."])
        let portions: [RecipePortion] = [
            .parse("60 ml milk"), .parse("60 ml milk"), .parse("2 shots espresso"),
            .init(name: batch.name, amount: 10, unit: "ml", componentID: batch.id),
            .init(name: "espresso", componentID: UUID(), savedVersionID: UUID()),
            .init(name: "one drop of espresso"), .init(name: "extra milk"),
            .init(name: "espresso", unit: "1 or 2 shots"),
            .init(name: "espresso", unit: "1-2 shots"), .init(name: "espresso (optional)")
        ]
        let serving = RecipePart(name: "Plum Latte", items: portions + [.init(name: "espresso"), .init(name: batch.name)],
                                 steps: ["Stir in two pours."], alternatives: ["Or use tea."])
        let draft = RecipeImport(drink: serving, components: [batch], warnings: ["Check both pours."])
        var findings = SocialFindings(recipes: [draft])
        SocialRecipeDrafts.checkReadings(in: &findings, evidence: [])
        let recipe = try #require(findings.recipes.first)
        #expect(recipe.drink.items == portions)
        #expect(recipe.drink.alternatives == serving.alternatives)
        #expect(recipe.components == [batch])
        #expect(recipe.warnings.contains("Check both pours."))
        SocialRecipeDrafts.checkReadings(in: &findings, evidence: [])
        #expect(findings.recipes == [recipe])
    }

    @Test func aKitchenSettingCannotHideTheFirstOfTwoMeasures() throws {
        let list = "Citrus Cooler\n200 ml green tea\n15 ml grapefruit juice"
        let first = "one teaspoon of honey", second = "2 tbsp lime juice"
        for line in [
            "In my cup, I mix \(first) and \(second).",
            "While it cools, add \(first) and \(second).",
            "For the base, \(first) and \(second).",
            "To a tall glass add \(first) and \(second).",
            "Whisk the \(first) with \(second).",
            "I also add \(first) and \(second)."
        ] {
            for spoken in [true, false] {
                let caption = spoken ? list : [list, line, "Stir well."].joined(separator: "\n")
                let blocks: [SocialEvidence] = spoken ? [
                    .init(kind: .speech, position: 5, text: line),
                    .init(kind: .speech, position: 8, text: "Stir well.")
                ] : []
                let result = SocialReader.read(source: short, caption: caption, supplemental: blocks)
                let serving = try #require(result.recipes.first)
                #expect(result.recipes.count == 1 && serving.components.isEmpty)
                #expect(serving.drink.items.map(\.name) == ["green tea", "grapefruit juice", "honey", "lime juice"], "\(line)")
                #expect(serving.drink.items.compactMap(\.amount) == [200, 15, 1, 2])
                #expect(serving.drink.steps.last == "Stir well.")
            }
        }
    }

    @Test func aStepEndingInAPreparationNameIsStillADirection() throws {
        let rows = [
            SocialEvidence(kind: .speech, position: 1, text: "Evening Tea\n150 ml green tea\n20 ml apple juice"),
            SocialEvidence(kind: .speech, position: 4, text: "Start with 8 ml vanilla syrup, then add 30 ml oat milk."),
            SocialEvidence(kind: .speech, position: 6, text: "Stir until smooth.")
        ]
        for timed in [true, false] {
            let blocks = SocialPostEvidence(caption: "Evening Tea", media: timed ? [] : rows, cues: timed ? rows : [])
            let value = SocialReader.read(source: short, caption: "Evening Tea", supplemental: blocks.blocks)
            let recipe = try #require(value.recipes.first)
            #expect(recipe.components.isEmpty && value.recipes.count == 1)
            #expect(recipe.drink.items.map(\.name) == ["green tea", "apple juice", "vanilla syrup", "oat milk"])
            #expect(recipe.drink.items.compactMap(\.amount) == [150, 20, 8, 30])
            #expect(recipe.drink.steps.first?.hasPrefix("Start with") == true)
            #expect(recipe.drink.steps.last == "Stir until smooth.")
        }
    }

    @Test func anUnrelatedClauseCannotSupplyItsSecondIngredient() throws {
        let heading = "Green Shake\n2 tsp matcha\n100 ml milk"
        for rejected in ["For the other serving use 5 g honey and 15 ml water.",
                         "I never use 5 g honey or 15 ml water.",
                         "I bought 5 g honey and 15 ml water.",
                         "You can order 5 g honey and 15 ml water."] {
            let value = SocialReader.read(source: short, caption: heading,
                supplemental: [.init(kind: .speech, position: 1, text: rejected),
                               .init(kind: .speech, position: 6, text: "Whisk thoroughly.")])
            let part = try #require(value.recipes.first?.drink)
            #expect(part.items.map(\.name) == ["matcha", "milk"])
            #expect(part.items.compactMap(\.amount) == [2, 100])
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func anUnlistedMeasuredAdditionCannotClearACompleteWrittenServing() throws {
        let caption = "Citrus chai\n110 ml black tea\n65 ml oat milk\nStir and serve."
        let source = "https://www.instagram.com/reel/QuietMorning/"
        func check(_ kind: SocialEvidence.Kind, _ text: String) -> SocialTicket {
            let result = SocialReader.read(source: source, caption: caption,
                                           supplemental: [.init(kind: kind, position: 1, text: text)])
            return SocialTicket(owner: "guest", source: source, findings: result)
        }
        for kind in [SocialEvidence.Kind.frame, .speech, .slide] {
            for extra in ["Add 12 ml orange syrup.", "Stir in two teaspoons of honey.", "6 g cinnamon",
                          "I used 4 ml fruit syrup in my drink today.", "6 g cinnamon (optional)",
                          "I usually add 13 ml orange syrup.", "We always finish with 8 g cocoa."] {
                var ticket = check(kind, extra)
                let draft = try #require(ticket.findings.recipes.first)
                #expect(draft.drink.items.map(\.amount) == [110, 65])
                #expect(draft.drink.steps == ["Stir and serve."])
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(kind) \(extra)")
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
            for same in ["Add 110 ml tea.", "65 milliliters oat milk", "Stir for 12 seconds.",
                         "I used 65 ml oat milk in my drink today.", "I usually add 65 ml oat milk.",
                         "We always buy a 300 ml shaker.", "I also whisk for 25 seconds.",
                         "Use a 300 ml mug.", "Nutrition facts\n6 g protein"] {
                let ticket = check(kind, same)
                let draft = try #require(ticket.findings.recipes.first)
                #expect(draft.isCompleteForSocialSave || ticket.draftForConfirmation != nil ||
                        ticket.captionForConfirmation != nil, "\(kind) \(same)")
            }
        }
    }

    @Test func measuredDirectionsForAnUnlinkedPreparationRequireReview() throws {
        let caption = "Citrus chai\n110 ml black tea\n65 ml oat milk\n12 ml orange syrup\nStir and serve."
        let method = "Make the orange syrup with 32 g sugar and 48 ml water. Simmer until clear."
        let inline = SocialReader.read(source: short, caption: caption + "\n" + method)
        let voice = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .speech, position: 2, text: method)
        ])
        let card = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .frame, position: 1, text: "To make the orange syrup, use 42 g sugar and 80 ml water.")
        ])
        let image = read("", slides: ["Citrus chai\n110 ml black tea\n65 ml oat milk\nAdd 12 ml orange syrup."])
        for result in [inline, voice, card, image] {
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.prefix(2).map(\.amount) == [110, 65])
            #expect(draft.selected.isEmpty)
            #expect(!draft.isCompleteForSocialSave)
            var ticket = SocialTicket(owner: "guest", source: draft.source, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            ticket.minimize()
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func aCountBehindAnIngredientAndAMeasureBeforeAKitchenPortionStillMatter() throws {
        let caption = "Market tea\n100 ml black tea\n14 g honey\nStir to dissolve."
        for text in ["Juice of two limes.", "Seeds from three vanilla pods.", "A 9 ml splash of milk.",
                     "One 6 g spoonful of jam."] {
            let result = SocialReader.read(source: short, caption: caption, supplemental: [
                .init(kind: .speech, position: 1, text: text)
            ])
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [100, 14])
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(text)")
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
        for text in ["A 14 g drizzle of honey.", "A 200 ml mug of tea.", "A 100 g bag of coffee"] {
            let result = SocialReader.read(source: short, caption: caption, supplemental: [
                .init(kind: .frame, position: 1, text: text)
            ])
            let ticket = SocialTicket(owner: "guest", source: short, findings: result)
            let draft = try #require(result.recipes.first)
            #expect(draft.isCompleteForSocialSave || ticket.draftForConfirmation != nil ||
                    ticket.captionForConfirmation != nil, "\(text)")
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func aDiscardedCaptionClauseCannotAuthorizeAPartialDrink() throws {
        let base = "Quiet chai\n90 ml black tea\n35 ml soy milk\nStir and serve."
        for phrase in ["I usually add 8 ml orange syrup.", "Juice of two lemons.",
                       "Add the juice of two limes.", "A 3 ml splash of cream."] {
            let result = SocialReader.read(source: short, caption: base + "\n" + phrase)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [90, 35])
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(phrase)")
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty, "\(phrase)")
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    @Test func extraMeasuredDirectionsStayWithTheirServingForReviewOnly() throws {
        let link = "https://www.instagram.com/reel/BreezyGlass/"
        let request = try #require(SocialPostLink(link))
        let credit = try #require(SocialPreviewCredit(request: request, original: link,
            resolved: "https://www.instagram.com/sunrise/reel/BreezyGlass"))
        let caption = "Peach tea\n120 ml black tea\n5 ml lime juice\nShake over ice."
        func read(_ evidence: [SocialEvidence]) -> SocialFindings {
            var result = SocialReader.read(source: link, caption: caption, supplemental: evidence, allowDirectionAdditions: true)
            result.credit = credit
            return result
        }
        var early = read([])
        early.awaitingMedia = true
        let initial = SocialTicket(owner: "guest", source: link, findings: early)
        let original = try #require(early.recipes.first?.drink)
        try #require(original.items.map(\.amount) == [120, 5])
        let reads: [[SocialEvidence]] = [
            [.init(kind: .speech, position: 1, text: "Peach tea. Pour 120 ml black tea. Stir in 12 ml peach syrup.")],
            [.init(kind: .frame, position: 2, text: "PEACH TEA"),
             .init(kind: .speech, position: 4, text: "Add 5 ml lime juice and 12 ml peach syrup.")],
            [.init(kind: .speech, position: 2, text: "Combine 120 ml black tea, 5 ml lime juice and 12 ml peach syrup.")],
            [.init(kind: .frame, position: 1, text: "Add 120 ml black tea and 5 ml lime juice."),
             .init(kind: .frame, position: 5, text: "Add 12 ml peach syrup.")]
        ]
        for evidence in reads {
            var partial = early
            SocialRecipeDrafts.checkReadings(in: &partial, evidence: evidence, caption: caption, allowDirectionAdditions: false)
            #expect(partial.recipes.first?.drink.items == original.items)
            let result = read(evidence)
            var live = initial
            live.checkVideo(.init(findings: result, stage: .video), against: initial)
            var saved = initial
            saved.saveWhenReady(continuing: initial)
            saved.finishPost(result)
            for var item in [SocialTicket(owner: "guest", source: link, findings: result), live, saved] {
                let drink = try #require(item.findings.recipes.first?.drink)
                #expect(drink.items.map(\.quantity) == ["120 ml", "5 ml", "12 ml"])
                #expect(drink.items.last?.name == "peach syrup")
                #expect(drink.steps == original.steps)
                #expect(item.draftForConfirmation == nil && item.captionForConfirmation == nil)
                item.confirm(.whenReady)
                item.minimize()
                #expect(item.valid && item.readyIDs(automatic: true).isEmpty)
            }
            var edited = initial
            edited.findings.recipes[0].drink.items[0].amount = 105
            edited.checkVideo(.init(findings: result, stage: .video), against: initial)
            #expect(edited.findings.recipes.first?.drink.items.map(\.amount) == [105, 5])
        }
    }

    @Test func extraMeasuresNeedOneContinuousUncontestedServing() throws {
        let caption = "Peach tea\n120 ml black tea\n5 ml lime juice\nShake over ice."
        let anchor = "Peach tea. Pour 120 ml black tea. "
        for text in ["Add 12 ml peach syrup.", "Pour 120 ml black tea. Add 12 ml peach syrup.",
                     "Lemon tea. Pour 120 ml black tea. Add 12 ml peach syrup.",
                     anchor + "Add 5 ml lime juice.", anchor + "Add 4 ml lime juice. Add 12 ml peach syrup.",
                     anchor + "Add 12 ml peach syrup or 8 ml nectar.", anchor + "Add 4 ml lime-juice.",
                     anchor + "Add 5 ml fresh lime juice.", anchor + "Add 1,000 ml peach syrup.",
                     anchor + "Add 12 ml peach syrup. Add 8 ml peach-syrup.",
                     anchor + "Add 12 ml peach syrup. Use 16 ml peach syrup.",
                     anchor + "For a second glass, add 12 ml peach syrup.",
                     anchor + "Add 12 ml peach syrup to the topping.", anchor + "Add 12 ml peach body cream.",
                     anchor + "Add 12 ml peach syrup. Set aside for later."] {
            let checked = SocialReader.read(source: short, caption: caption, supplemental: [
                .init(kind: .speech, position: 1, text: text)
            ], allowDirectionAdditions: true)
            #expect(checked.recipes.first?.drink.items.map(\.amount) == [120, 5], "\(text)")
        }
        for limit in ["Double the recipe.", "Add only the listed ingredients.", "Stir in just the ingredients above."] {
            let qualified = SocialReader.read(source: short, caption: caption + "\n" + limit, supplemental: [
                .init(kind: .speech, position: 1, text: anchor + "Add 12 ml peach syrup.")
            ], allowDirectionAdditions: true)
            #expect(qualified.recipes.first?.drink.items.map(\.amount) == [120, 5], "\(limit)")
        }
        let inline = SocialReader.read(source: short,
            caption: "Peach tea\nCombine 120 ml black tea and 5 ml lime juice. Shake over ice.", supplemental: [
                .init(kind: .speech, position: 1, text: anchor + "Add 12 ml peach syrup.")
            ], allowDirectionAdditions: true)
        #expect(inline.recipes.first?.drink.items.map(\.amount) == [120, 5, 12])
        let distant = SocialReader.read(source: short, caption: caption, supplemental: [
            .init(kind: .frame, position: 1, text: "Peach tea"),
            .init(kind: .speech, position: 40, text: "Pour 120 ml black tea. Add 12 ml peach syrup.")
        ], allowDirectionAdditions: true)
        #expect(distant.recipes.first?.drink.items.map(\.amount) == [120, 5])
    }
}
#endif

#if DEBUG
struct SocialRecipeMeasureTests {
    private let base = "Silk Road Coffee\n61 ml brewed coffee\n118 ml macadamia milk"
    private let method = "Shake and serve chilled."

    private func ticket(_ caption: String, extra: [SocialEvidence] = []) -> SocialTicket {
        let url = "https://www.tiktok.com/@kettlelab/video/650358393"
        return SocialTicket(owner: "guest", source: url, findings:
            SocialReader.read(source: url, caption: caption, supplemental: extra))
    }

    private func permitsShortcut(_ ticket: SocialTicket) -> Bool {
        var copy = ticket
        if copy.draftForConfirmation != nil || copy.captionForConfirmation != nil { return true }
        copy.confirm(.whenReady)
        copy.minimize()
        return !copy.readyIDs(automatic: true).isEmpty
    }

    @Test func leadingDecimalAndAbbreviationSurviveANumberedCaption() throws {
        let flat = "Rainforest Mocha: • 2.25 oz espresso • 35 g white chocolate • 4.75 fl oz soy milk • "
        let method = " 1) Melt the white chocolate into the espresso. Add the soy milk and stir."
        for (raw, expected) in [(".078 oz", "oz"), (".078 tsps.", "tsp"), (".078 fl. oz.", "fl oz")] {
            let read = ticket(flat + raw + " anise syrup" + method)
            let item = try #require(read.findings.recipes.first?.drink.items.last)
            #expect(item.name == "anise syrup")
            #expect(item.amount == 0.078)
            #expect(item.unit == expected)
            #expect(permitsShortcut(read))
        }
    }

    @Test func pluralAndMetricUnitsStayWithTheDoseOnEveryTrack() throws {
        for (raw, value, unit) in [("1.8 cl", 1.8, "cl"), ("11 mls", 11, "ml"), ("6 gms", 6, "g"),
                                   ("3 fluid ounces", 3, "fl oz"), ("2 tsps.", 2, "tsp"), ("2 tbsps", 2, "tbsp")] {
            let row = raw + " apple cordial"
            let caption = [base, row, method].joined(separator: "\n")
            let narration = "Start with 61 ml brewed coffee. Combine with 118 ml macadamia milk. Add " + row + ". " + method
            for read in [ticket(caption), ticket("", extra: [.init(kind: .frame, position: 1, text: caption)]),
                         ticket("Silk Road Coffee", extra: [.init(kind: .speech, position: 1, text: narration)])] {
                let draft = try #require(read.findings.recipes.first)
                #expect(draft.drink.items.contains { $0.amount == value && $0.unit == unit && $0.name == "apple cordial" })
            }
        }
    }

    @Test func unresolvedMarksAndSplitAmountsNeedReview() throws {
        for row in ["3? ml date syrup", "1 tbsp? grape jam", "~9g carob powder", "≈18ml fig syrup",
                    "4 ml + 3 ml date syrup", "3 g plus extra ground cinnamon", "2 * 6 g ginger"] {
            let caption = [base, row, method].joined(separator: "\n")
            for read in [ticket(caption), ticket("", extra: [.init(kind: .frame, position: 1, text: caption)]),
                         ticket(base + "\n" + method, extra: [.init(kind: .speech, position: 1, text: "Add " + row + ".")])] {
                #expect(read.findings.recipes.count == 1)
                #expect(!permitsShortcut(read), "Unresolved dose \(row)")
            }
        }
    }

    @Test func anUnlistedIngredientInTheMethodNeedsReview() {
        let caption = base + "\n" + method
        for addition in ["Stir in some plum jam.", "Whisk in grated nutmeg.", "Add a bit of guava nectar."] {
            for read in [ticket(caption + "\n" + addition), ticket(caption, extra: [.init(kind: .speech, position: 1, text: addition)])] {
                #expect(read.findings.recipes.count == 1)
                #expect(!permitsShortcut(read), "Missing ingredient \(addition)")
            }
        }
    }

    @Test func alternateUnitsForOneDoseAndLinkedBatchesStillConfirm() throws {
        let ordinary = ticket("Garden Tonic • 2 oz brewed coffee, approx. 59 ml • 6 g dark cocoa • 4 fl oz hazelnut milk, about 118 ml 1. Whisk until smooth. 2. Pour into a glass.")
        #expect(permitsShortcut(ordinary))
        #expect(ordinary.findings.recipes.first?.drink.items.map(\.quantity) == ["2 oz", "6 g", "4 fl oz"])
        let recipe = [base, "9 ml sage syrup", method, "Sage syrup", "78 g brown sugar", "124 ml water", "Simmer and strain."]
            .joined(separator: "\n")
        let linked = ticket(recipe)
        let draft = try #require(linked.findings.recipes.first)
        #expect(draft.selected.count == 1)
        #expect(draft.drink.items.last?.componentID == draft.selected.first?.id)
        #expect(permitsShortcut(linked))
    }

    @Test func celsiusInstructionsAndLinkedReferencesStayAvailable() {
        let hot = [base, method, "Heat to 81 C before serving."].joined(separator: "\n")
        #expect(permitsShortcut(ticket(hot)))
        let foamed = [base, "Steam the milk.", "Pour in steamed milk.", "Stir until smooth."].joined(separator: "\n")
        #expect(permitsShortcut(ticket(foamed)))
        let uncertain = [base, "1½ C coconut cream", method].joined(separator: "\n")
        #expect(!permitsShortcut(ticket(uncertain)))
    }

    @Test func keepNonstandardAndSplitMeasuresLiteral() throws {
        for (measure, label) in [("3 mini scoops", "ginger powder"), ("1 small capful", "almond extract"),
                                 ("2 sachets", "lavender sugar"), ("1–2 heaping tbsp", "honey"),
                                 ("4 ml + 3 ml", "date syrup"), ("1 tsp (adjust to taste)", "nutmeg")] {
            let caption = [base, measure + " " + label, method].joined(separator: "\n")
            for read in [ticket(caption), ticket("", extra: [.init(kind: .frame, position: 1, text: caption)])] {
                let draft = try #require(read.findings.recipes.first)
                #expect(draft.drink.items.contains { $0.name == label && $0.amount == nil && $0.unit == measure })
                #expect(!permitsShortcut(read))
            }
        }
    }

    @Test func directionWithAnEstimateCannotLoseAnUnlistedIngredient() throws {
        let caption = base + "\n" + method
        for cue in ["Add about 4 ml peach syrup.", "Add one spoon of tahini.", "Add 5 dashes grape bitters."] {
            let draft = ticket(caption, extra: [.init(kind: .speech, position: 4, text: cue)])
            #expect(!permitsShortcut(draft))
            let items = try #require(draft.findings.recipes.first?.drink.items)
            #expect(items.map(\.quantity) == ["61 ml", "118 ml"])
        }
        let same = ticket(caption, extra: [.init(kind: .speech, position: 4, text: "Add about 118 ml milk.")])
        #expect(permitsShortcut(same))
    }

    @Test func condensedOrCompoundInstructionsStillNeedTheirIngredients() {
        let flat = "Silk Road Coffee: • 61 ml brewed coffee • 118 ml macadamia milk 1. Stir in some plum jam. 2. Shake and serve chilled."
        #expect(!permitsShortcut(ticket(flat)))
        for addition in ["For my glass, add ginger juice.", "Shake with honey and cardamom.", "Combine with fresh thyme leaves."] {
            let read = ticket([base, method, addition].joined(separator: "\n"))
            #expect(read.findings.recipes.count == 1)
            #expect(!permitsShortcut(read))
        }
        let repeatBase = ticket(base + "\nCombine with the coffee and milk.")
        #expect(permitsShortcut(repeatBase))
    }

    @Test func distinctCuesKeepTheirOwnDosesAndInstructions() throws {
        let name = "Rainforest Mocha"
        for word in ["Use the soy milk.", "Set to 94 °C.", "Never stir over heat.", "1.2 c honey"] {
            let rows = ["2.25 oz espresso", "35 g white chocolate", "4.75 fl oz soy milk", word, "Melt the white chocolate into the espresso. Add the soy milk and stir."]
            let cues = rows.enumerated().map { SocialEvidence(kind: .speech, position: $0.offset * 2 + 1, text: $0.element) }
            let observations = SocialPostEvidence(caption: name, media: [], cues: cues)
            let drink = try #require(ticket(name, extra: observations.blocks).findings.recipes.first?.drink)
            #expect(drink.items.contains { $0.name == "soy milk" && $0.amount == 4.75 && $0.unit == "fl oz" })
            if word == "1.2 c honey" {
                #expect(drink.items.contains { $0.name == "honey" && $0.amount == 1.2 && $0.unit == "cup" })
            }
        }
        #expect(!SocialRecipeDrafts.separateMeasuredRows("4.75 fl oz", "soy milk"))
        #expect(!SocialRecipeDrafts.separateMeasuredRows("2 tbsp of", "macadamia cream"))
    }
}

struct SocialRecipePatternTests {
    @Test func fractionBoundariesAreStableWhenTheReadFillsItsPatternBudget() {
        let pairs = [("½", #"^\d+$"#), ("1½", #"^\d+$"#), ("¼", #"^\D$"#),
                     ("¾", #"^\w$"#), ("⅛", #"^\W$"#), ("½", #"\b"#),
                     ("⅔", #"\B"#), ("Ⅳ", #"^\d+$"#), ("½ tsp", #"^\d\b"#),
                     ("2½oz", #"^\d+oz$"#), ("２", #"^\d$"#)]
        for (input, pattern) in pairs {
            let expected = input.recipeContains(pattern)
            let fresh = RecipeMatchers.duringRead { input.recipeContains(pattern) }
            #expect(fresh == expected)
        }
        RecipeMatchers.duringRead {
            for index in 0..<410 { _ = RecipeMatchers.cached("fill-\(index)") }
            for (input, pattern) in pairs {
                let expected = input.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
                #expect(input.recipeContains(pattern) == expected)
            }
        }
    }

    @Test func regularExpressionsStayLocalToOneRead() throws {
        #expect(RecipeMatchers.cached("tea") == nil)
        let prior = RecipeMatchers.duringRead { () -> NSRegularExpression? in
            let pattern = RecipeMatchers.cached("tea")
            let nested = RecipeMatchers.duringRead { RecipeMatchers.cached("tea") }
            #expect(pattern != nil)
            #expect(pattern === nested)
            #expect(pattern !== RecipeMatchers.cached("tea", ignoreCase: false))
            #expect(RecipeMatchers.cached("\u{e9}") !== RecipeMatchers.cached("e\u{301}"))
            return pattern
        }
        #expect(RecipeMatchers.cached("tea") == nil)
        let next = RecipeMatchers.duringRead { RecipeMatchers.cached("tea") }
        #expect(next != nil)
        #expect(prior !== next)
    }

    @Test func exhaustedCachePreservesMatchingAndReplacement() {
        RecipeMatchers.duringRead {
            let first = RecipeMatchers.cached("latte")
            #expect(first != nil)
            for index in 0..<1_000 { _ = RecipeMatchers.cached("test-\(index)") }
            #expect(RecipeMatchers.cached("test-1001") == nil)
            #expect(first === RecipeMatchers.cached("latte"))
            #expect("A cup of TEA".recipeContains("tea$"))
            #expect("Two Cups".recipeGroups(#"^(Two)\s+(cups)$"#) == ["Two", "Cups"])
            #expect("Two Cups".recipeReplacing(#"^(\w+)\s+(\w+)$"#, with: "$2=$1") == "Cups=Two")
        }
    }

    @Test func cachedMatchesCapturesAndReplacementsPreserveFoundationSemantics() {
        let inputs = ["", "Tea", "2oz espresso", "1½ tbsp cocoa", "cañón", "n\u{303}", "🇮🇹 ☕️", "가나다", "Cafe\n3 tsp cocoa", "١٢ شاي", "ßΔ"]
        let patterns = ["^", "$", #"^(.*?)$"#, #"(\d+)\s*(oz|TSP)"#, #"(\p{L}+)(\d+)?"#,
                        #"(?im)^([\p{L}]+)"#, #"(?<=\d)(?=\p{L})"#, #"[\u2190-\u21FF]"#, #"(?i)Tea"#, #"^a?$"#]
        for input in inputs {
            for pattern in patterns {
                let expected = input.recipeContains(pattern)
                let groups = input.recipeGroups(pattern)
                let changed = input.replacingOccurrences(of: pattern, with: "<$0>", options: .regularExpression)
                RecipeMatchers.duringRead {
                    #expect(input.recipeContains(pattern) == expected)
                    #expect(input.recipeGroups(pattern) == groups)
                    #expect(input.recipeReplacing(pattern, with: "<$0>") == changed)
                }
            }
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    private func spokenPour(_ additions: [String], channel: SocialEvidence.Channel = .timed) -> SocialTicket {
        let steps = ["Pour 110 ml oat milk.", "Add 2 tsp honey."] + additions + ["Shake until foamy."]
        let supplemental = steps.enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset * 2, text: $0.element, channel: channel)
        }
        return SocialTicket(owner: "guest", source: short,
            findings: SocialReader.read(source: short, caption: "Cloud latte", supplemental: supplemental))
    }

    @Test func espressoCountsBelongInTheIngredientsAndStayInTheDirections() throws {
        for (step, count) in [("Pull a single shot of espresso.", 1), ("Brew a double espresso.", 2),
                              ("Stir in one double shot of espresso.", 2), ("Pull a triple-shot espresso.", 3),
                              ("Add two espresso shots.", 2), ("Top it with a quadruple espresso.", 4),
                              ("Dissolve 4 g cocoa in a double shot of espresso.", 2),
                              ("Add 8 ml vanilla syrup and a triple espresso.", 3)] {
            for channel in [SocialEvidence.Channel.spoken, .timed] {
                let ticket = spokenPour([step], channel: channel)
                let drink = try #require(ticket.findings.recipes.first?.drink)
                let shots = drink.items.filter { $0.name.lowercased() == "espresso" }
                #expect(shots.map(\.amount) == [Double(count)], "\(step)")
                #expect(shots.first?.unit == (count == 1 ? "shot" : "shots"), "\(step)")
                #expect(drink.steps.contains(step))
                #expect(!drink.items.contains(where: { $0.name.placeWords.contains(" shot") }))
                if step.hasPrefix("Dissolve") { #expect(drink.items.contains { $0.name == "cocoa" && $0.amount == 4 }) }
                if step.hasPrefix("Add 8") { #expect(drink.items.contains { $0.name == "vanilla syrup" && $0.amount == 8 }) }
            }
        }
        let split = spokenPour(["Pull a triple", "shot of espresso."])
        let drink = try #require(split.findings.recipes.first?.drink)
        #expect(drink.items.contains { $0.name == "espresso" && $0.amount == 3 })
        #expect(drink.steps.contains("Pull a triple shot of espresso."))
    }

    @Test func aShorthandThatSuppliesTheSecondDoseStillNeedsReview() throws {
        let result = SocialReader.read(source: short, caption: "Morning cortado", supplemental: [
            .init(kind: .speech, position: 1, text: "Warm 95 ml milk.", channel: .timed),
            .init(kind: .speech, position: 3, text: "Pull a triple espresso.", channel: .timed),
            .init(kind: .speech, position: 6, text: "Stir and serve.", channel: .timed)
        ])
        var ticket = SocialTicket(owner: "guest", source: short, findings: result)
        let draft = try #require(ticket.findings.recipes.first)
        #expect(draft.drink.items.map(\.amount) == [95, 3])
        #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
    }

    @Test func disputedOrUnassignedCountsStayInReviewWithoutDisablingUnrelatedDirections() throws {
        for text in ["Pull a double shot.", "Pull a double shot in the espresso machine.", "Add a single or double shot of espresso.",
                     "Pull a double espresso or skip it.", "Use a double espresso if you want.",
                     "Add 2 espresso shots instead of 3.", "Pull a double espresso for the foam.",
                     "Double the amount of honey.", "Pull two shots of espresso, 30 ml each.",
                     "Dissolve 4 g cocoa in warm water."] {
            var ticket = spokenPour([text])
            let draft = try #require(ticket.findings.recipes.first)
            #expect(!draft.drink.items.contains { $0.name == "each" || $0.name.contains(" in warm water") }, "\(text)")
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(text)")
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty, "\(text)")
        }
        let timed = spokenPour(["Pull a double espresso for 25 seconds."])
        #expect(timed.findings.recipes.first?.drink.items.map(\.amount) == [110, 2, 2])
        #expect(timed.draftForConfirmation != nil)
        for text in ["Use a double boiler.", "Use a single shot glass.", "Use a double espresso machine.",
                     "Let it sit in the fridge for two days.", "Mix for two minutes.", "Serve in two glasses.",
                     "I ordered a triple espresso yesterday.", "Use freshly ground coffee less than three days old."] {
            let ticket = spokenPour([text])
            let draft = try #require(ticket.findings.recipes.first)
            #expect(draft.drink.items.map(\.amount) == [110, 2], "\(text)")
            #expect(ticket.draftForConfirmation != nil || ticket.captionForConfirmation != nil ||
                    draft.isCompleteForSocialSave, "\(text)")
        }
    }
}
#endif

#if DEBUG
extension SocialRecipeDraftTests {
    private func assertNeedsRecipeReview(_ caption: String, alongside evidence: [SocialEvidence] = []) throws {
        for source in ["https://www.tiktok.com/@studio/video/65321", "https://www.instagram.com/reel/Studio572/"] {
            let result = SocialReader.read(source: source, caption: caption, supplemental: evidence)
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            let draft = try #require(result.recipes.first)
            #expect(draft.drink.items.contains { $0.name == "maple syrup" && $0.amount == 9 })
            #expect(!draft.isCompleteForSocialSave)
            #expect(ticket.captionForConfirmation == nil)
            #expect(ticket.draftForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aMethodHeadingDoesNotValidateCommentaryOrUnfinishedDirections() throws {
        let card = "Cedar Maple Latte\nIngredients:\n165 ml milk\n40 ml espresso\n9 ml maple syrup\nDirections:\n"
        for method in ["The steps are on my website.", "I love the taste.", "Recipe in bio.",
                       "Comment for part two.", "Mix the syrup with the coffee, then",
                       "I love freshly steamed milk.", "Add this drink to your favorites."] {
            try assertNeedsRecipeReview(card + method)
        }
        for method in ["Stir the syrup into the espresso. Add the milk.", "Pour over ice.", "Whisk until smooth.",
                       "With the milk chilled, whisk in the espresso.", "Slowly pour in the milk.",
                       "I just add milk and stir.", "I stirred in the syrup."] {
            let finding = SocialReader.read(source: "https://www.instagram.com/reel/Studio572/", caption: card + method)
            #expect(finding.recipes.first?.isCompleteForSocialSave == true)
        }
    }

    @Test func aLostMeasurementInsideACaptionNeedsReview() throws {
        let card = "Cedar Maple Latte\nIngredients:\n165 ml milk\n40 ml espresso\n9 ml maple syrup\n"
        let method = "\nMethod:\nStir the syrup into the espresso.\nAdd the milk."
        for extra in ["1 tsp each of cocoa and cinnamon", "2 tbsp walnut pieces, chopped", "1 tbsp (15 ml) vanilla"] {
            try assertNeedsRecipeReview(card + extra + method)
        }
        for kind in [SocialEvidence.Kind.frame, .speech, .slide] {
            let image = card + "5 g dark chocolate, grated" + method
            try assertNeedsRecipeReview("", alongside: [.init(kind: kind, position: 1, text: image)])
        }
        let source = "https://www.tiktok.com/@studio/video/65321"
        let valid = SocialReader.read(source: source, caption: card + "1 tsp cocoa and 2 tsp sugar" + method)
        let ticket = SocialTicket(owner: "guest", source: source, findings: valid)
        #expect(ticket.draftForConfirmation?.drink.items.count == 5)
    }

    @Test func withdrawnIngredientsNeedReviewEvenWhenNoNewAmountIsGiven() throws {
        let card = "Cedar Maple Latte\nIngredients:\n165 ml milk\n40 ml espresso\n9 ml maple syrup\nMethod:\nMix the espresso and syrup.\nAdd milk."
        for change in ["Don't use maple syrup.", "Omit the maple syrup.", "Swap the maple syrup for honey."] {
            try assertNeedsRecipeReview(card + "\n" + change)
            try assertNeedsRecipeReview(card, alongside: [.init(kind: .frame, position: 3, text: change)])
        }
        let source = "https://www.instagram.com/reel/Studio572/"
        let other = SocialReader.read(source: source, caption: card + "\nSkip the ad.")
        let otherTicket = SocialTicket(owner: "guest", source: source, findings: other)
        #expect(otherTicket.draftForConfirmation != nil)
    }

    @Test func withdrawingAnIngredientIsDifferentFromMovingIt() throws {
        let card = "Ember Tea Latte\nIngredients:\n130 ml milk\n2 oz tea\n9 ml maple syrup\nDirections:\nMix the tea and syrup. Add milk."
        for change in ["Remove the maple syrup from this recipe.", "The syrup was a mistake.",
                       "Forget the maple syrup.", "Leave the milk out."] {
            try assertNeedsRecipeReview(card + "\n" + change)
        }
        for movement in ["Remove the milk from the heat.", "Drop the syrup into the cup.",
                         "Don't forget the maple syrup."] {
            let source = "https://www.instagram.com/reel/Studio572/"
            let result = SocialReader.read(source: source, caption: card + "\n" + movement)
            let draft = try #require(result.recipes.first)
            #expect(!draft.warnings.contains("Check the ingredients against the later directions."))
        }
    }

    @Test func aQualifiedInstructionBetweenStepsKeepsItsPlaceAndDose() throws {
        let title = "Amber Orchard Tea"
        let card = title + "\n165 ml tea\n4 tsp plum syrup\nStir gently.\n"
        let last = "Serve in a tall glass."
        for direction in ["Slowly pour over ice.", "Once cold, shake again.", "Step 2: Froth well.",
                          "I always whisk it first.", "Give it a shake."] {
            let text = card + direction + "\n" + last
            let pictures = text.split(separator: "\n").map(String.init)
            for result in [SocialReader.read(source: source, caption: text), read(title, slides: pictures)] {
                let drink = try #require(result.recipes.first)
                #expect(drink.drink.steps == ["Stir gently.", direction, last])
                #expect(drink.drink.items.map(\.quantity) == ["165 ml", "4 tsp"])
                #expect(!drink.isCompleteForSocialSave)
            }
        }
        let speech = ["Stir in 165 ml tea and 4 tsp plum syrup.", "Gently whisk in 7 g sugar.", last]
        let blocks = speech.enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset + 1, text: $0.element)
        }
        let result = SocialReader.read(source: short, caption: title, supplemental: blocks)
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.items.map(\.quantity) == ["165 ml", "4 tsp", "7 g"])
        #expect(drink.steps == speech)
    }

    @Test func speculativeCommandsCannotChangeAnActiveRecipe() throws {
        let title = "Woodland Latte"
        let lines = [title, "105 ml whole milk", "12 ml syrup", "Mix until smooth."]
        for distraction in ["I rarely add cream.", "Make sure to add to favorites.",
                            "Probably stir gently.", "Carefully add milk?", "Give it a like."] {
            let result = read(title, slides: lines + [distraction, "Serve cold."])
            let drink = try #require(result.recipes.first?.drink)
            #expect(drink.items.map(\.quantity) == ["105 ml", "12 ml"])
            #expect(drink.steps == ["Mix until smooth.", "Serve cold."])
        }
        let conflict = read(title, slides: lines + ["Slowly add 7 ml syrup.", "Serve cold."])
        var ticket = SocialTicket(owner: "guest", source: source, findings: conflict)
        #expect(conflict.recipes.first?.drink.items.map(\.quantity) == ["105 ml", "12 ml"])
        #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
    }

    @Test func missingGarnishesRequireReviewWithoutInventingAmounts() throws {
        let title = "Citrine Matcha"
        let rows = [title, "140 ml milk", "3 g matcha", "Stir well."]
        for added in ["Top with fresh basil.", "Add vanilla.", "Gently stir in grated ginger."] {
            let text = (rows + [added]).joined(separator: "\n")
            for result in [SocialReader.read(source: source, caption: text), read(title, slides: rows + [added])] {
                let drink = try #require(result.recipes.first)
                #expect(drink.drink.items.compactMap(\.amount) == [140, 3])
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
        let complete = [title, "180 ml tea", "1 tsp vanilla extract", "12 g basil", "Stir well.",
                        "Add vanilla.", "Top with fresh basil."]
        let result = read(title, slides: complete)
        let ticket = SocialTicket(owner: "guest", source: source, findings: result)
        #expect(ticket.draftForConfirmation != nil)
    }

    @Test func anIngredientBetweenMeasurementsKeepsItsOwnEmptyQuantity() throws {
        let title = "Twilight Coffee"
        let first = "40 ml espresso"
        let last = "Shake with ice."
        for list in ["8 ml peach syrup, soy milk and 2 tsp sugar",
                     "2 tsp sugar + soy milk + 8 ml peach syrup"] {
            let rows = [title, first, list, last]
            let speech = ["Add \(first).", "Add \(list).", last].enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset + 1, text: $0.element)
            }
            for result in [read(title, slides: rows),
                           SocialReader.read(source: source, caption: rows.joined(separator: "\n")),
                           SocialReader.read(source: short, caption: title, supplemental: speech)] {
                let drink = try #require(result.recipes.first?.drink)
                #expect(drink.items.count == 4)
                #expect(drink.items.contains { $0.name == "peach syrup" && $0.quantity == "8 ml" })
                #expect(drink.items.contains { $0.name == "sugar" && $0.quantity == "2 tsp" })
                #expect(drink.items.contains { $0.name == "soy milk" && $0.quantity.isEmpty })
                var ticket = SocialTicket(owner: "guest", source: result.recipes[0].source, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aQualificationCannotBecomeAnotherIngredient() throws {
        for note in ["chilled", "no cream", "minus sugar", "stir gently"] {
            let result = read("Apple Chai", slides: ["Apple Chai", "1 tsp jam", "30 ml tea, \(note)",
                                                    "120 ml milk", "Mix slowly."])
            let drink = try #require(result.recipes.first?.drink)
            #expect(!drink.items.contains { $0.name == note || $0.name == "cream" || $0.name == "sugar" })
        }
    }

    @Test func aMeasuredRowWithAnUnknownBaseCannotQuietlyDisappear() throws {
        for row in ["6 g tamarind, soy milk and 2 tsp honey", "7 g sesame + lime juice"] {
            let result = read("Misty Tea", slides: ["Misty Tea", "120 ml green tea", row, "30 ml cream", "Shake well."])
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            _ = try #require(result.recipes.first)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aQualifiedLaterDoseChallengesButCannotExtendACompleteDrink() throws {
        let card = "Clover Tea\n180 ml tea\n17 ml peach juice\nMix well.\nChill overnight."
        for kind in [SocialEvidence.Kind.speech, .frame] {
            for phrase in ["Slowly stir in 11 ml peach juice.", "Step 2: Add 7 ml honey.", "Once cool, add 8 ml peach juice."] {
                let extra = SocialEvidence(kind: kind, position: 3, text: phrase)
                let result = SocialReader.read(source: short, caption: card, supplemental: [extra])
                let drink = try #require(result.recipes.first?.drink)
                #expect(drink.items.map(\.quantity) == ["180 ml", "17 ml"])
                #expect(drink.steps == ["Mix well.", "Chill overnight."])
                var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aMethodCanBeginOnTheLastMeasuredCaptionRow() throws {
        let mixtures = ["60 ml espresso, 150 ml milk, 1,5 tsp maple syrup",
                        "60 ml espresso\n150 ml milk\n1,5 tsp maple syrup",
                        "60 ml espresso + 150 ml milk + 1,5 tsp maple syrup"]
        for mixture in mixtures {
            for (join, step) in [(", ", "then shake for 20 seconds."), (" and ", "whisk until smooth.")] {
                let caption = "Maple Latte\n" + mixture + join + step + "\nServe cold."
                let result = SocialReader.read(source: short, caption: caption)
                let draft = try #require(result.recipes.first)
                #expect(result.recipes.count == 1)
                #expect(draft.drink.items.map(\.name) == ["espresso", "milk", "maple syrup"])
                #expect(draft.drink.items.map(\.amount) == [60, 150, 1.5])
                #expect(draft.drink.steps == [step, "Serve cold."])
                var ticket = SocialTicket(owner: "guest", source: short, findings: result)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aMeasuredCaptionCommandKeepsItsDoseAndConflicts() throws {
        let list = "Pear Tea\n100 ml black tea, 20 ml pear juice, then "
        let step = "add 1/2 tsp honey."
        let result = SocialReader.read(source: short, caption: list + step)
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["black tea", "pear juice", "honey"])
        #expect(draft.drink.items.map(\.amount) == [100, 20, 0.5])
        #expect(draft.drink.steps == ["then " + step])
        #expect(!draft.isCompleteForSocialSave)
        for extra in ["add 15 ml pear juice.", "stir well.\nCorrection: 15 ml pear juice."] {
            let conflict = SocialReader.read(source: short, caption: list + extra + "\nServe cold.")
            let recipe = try #require(conflict.recipes.first)
            #expect(recipe.drink.items.map(\.amount) == [100, 20])
            #expect(recipe.warnings.contains { $0.contains("15 ml") && $0.contains("20 ml") })
            var ticket = SocialTicket(owner: "guest", source: short, findings: conflict)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aJoinedDirectionCannotHideADoseAndEnableQuickConfirmation() throws {
        let list = "Birch Latte\n60 ml espresso, 150 ml milk, "
        for ending in ["1 tbsp honey and crushed nuts, then stir well.",
                       "2 tsp vanilla syrup or 3 tsp honey, then stir well.",
                       "then stir for 20 seconds then add 30 ml milk.",
                       "then stir for 1 minute and add 2 tsp vanilla syrup.",
                       "then add 1 tsp syrup or 2 tsp cinnamon."] {
            let result = SocialReader.read(source: short, caption: list + ending)
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil, "\(ending)")
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty, "\(ending)")
        }
    }

    @Test func aCaptionListDoesNotTurnAnAsideIntoAMethod() throws {
        let list = "Cedar Coffee\n60 ml espresso, 150 ml milk"
        for phrase in [", then add this to your favorites.", ", then stir?", ", then add cream if desired.",
                       ", then don't whisk.", ", then add 10 ml honey instead of 5 ml.", ", then add 3 tsp.",
                       " and shake mix.", " and blend of spices.", ", then stir the other drink.",
                       ", then add to saved posts."] {
            let result = SocialReader.read(source: short, caption: list + phrase)
            #expect(result.recipes.allSatisfy { !$0.drink.hasMethod && !$0.isCompleteForSocialSave })
        }
        let command = "Mix 60 ml espresso with 150 ml milk, then shake for 15 seconds."
        let result = SocialReader.read(source: short, caption: "Cedar Coffee\n" + command)
        let drink = try #require(result.recipes.first?.drink)
        #expect(drink.steps == [command])
    }

    @Test func aVerbAfterAMeasuredListNeedsAPreparationTarget() throws {
        let header = "Fennel Tea\n1/2 tsp sugar, 100 ml iced tea"
        for tail in ["blend into our audience.", "add my sister to the group.", "serve as an example.",
                     "add some pictures for the blog.", "shake mix", "stir up excitement for the event."] {
            for join in [", then ", " and "] {
                let result = SocialReader.read(source: short, caption: header + join + tail)
                #expect(result.recipes.allSatisfy { $0.drink.steps.isEmpty && !$0.isCompleteForSocialSave }, "\(join)\(tail)")
                let ticket = SocialTicket(owner: "guest", source: short, findings: result)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
            }
        }
    }

    @Test func aSeparatedListKeepsFractionsAndDirectionsInTheirOwnFields() throws {
        let header = "Cocoa Latte\n1/2 tsp cinnamon / 25 ml espresso / 160 ml oat milk"
        for tail in ["stir for 10 seconds.", "whisk until frothy.", "pour into a glass.", "mix well.",
                     "serve over ice.", "add the cinnamon."] {
            let result = SocialReader.read(source: short, caption: header + ", then " + tail + "\nServe chilled.")
            let only = try #require(result.recipes.first)
            #expect(only.drink.steps == ["then " + tail, "Serve chilled."], "\(tail)")
            #expect(only.drink.items.map(\.amount) == [0.5, 25, 160])
            var ticket = SocialTicket(owner: "guest", source: short, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }
}
#endif
