#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialRecipeDraftTests {
    private let source = "https://www.tiktok.com/@bakery/photo/910"
    private let short = "https://www.tiktok.com/t/FromAShare"

    private func read(_ title: String, slides: [String]) -> SocialFindings {
        let images = slides.enumerated().map {
            SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element)
        }
        return SocialReader.read(source: source, caption: title, supplemental: images)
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
}
#endif
