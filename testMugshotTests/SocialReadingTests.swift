#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialReadingTests {
    private let source = "https://www.tiktok.com/@example/video/123"
    private let captured = """
    {
      "cafes":[{"name":"Leaf House","city":"Portland","area":"Pearl District","tip":"Try the cortado.","refs":[1]}],
      "recipes":[{"name":"Orchard Latte","ingredients":[
        {"name":"espresso","quantity":"2 shots","ref":1},
        {"name":"maple syrup","quantity":"15 ml","ref":1},
        {"name":"orchard spice mix","quantity":"1/4 tsp","ref":1}],
        "steps":["Pour over ice."],"yield":"1 glass","alternatives":["Use 30 ml for a sweeter cup."],
        "tools":["hand frother"],"components":[{"name":"Orchard spice mix","ingredients":[
          {"name":"ground ginger","quantity":"1 tsp","ref":2},{"name":"cloves","quantity":"1/4 tsp","ref":2}],
          "steps":["Mix in a jar."],"yield":"15 lattes"}],"refs":[1,2]}],
      "partial":false
    }
    """
    private let parts = [
        SocialReadingInput(kind: "frame", position: 0, text: """
        Leaf House / Portland / Pearl District
        Try the cortado.
        Orchard Latte
        2 shots espresso
        15 ml maple syrup
        1/4 tsp orchard spice mix
        Pour over ice.
        """),
        SocialReadingInput(kind: "frame", position: 16, text: """
        Orchard spice mix
        1 tsp ground ginger
        1/4 tsp cloves
        Mix in a jar.
        """)
    ]

    @Test func aStructuredResultPreservesThePrivateSourceAndSeparatesServingsFromBatches() throws {
        let body = try JSONDecoder().decode(SocialReading.self, from: Data(captured.utf8))
        let result = try body.findings(source: source, evidence: parts)
        #expect(result.cafes.first?.name == "Leaf House" && result.cafes.first?.tip == "Try the cortado.")
        #expect(result.cafes.first?.chosen == nil)
        let drink = try #require(result.recipes.first)
        let batch = try #require(drink.selected.first)
        #expect(batch.yield == "15 lattes" && batch.items.map(\.amount) == [1, 0.25])
        #expect(drink.drink.items.count == 3 && drink.drink.items.last?.componentID == batch.id)
        #expect(drink.drink.items.last?.amount == 0.25)
        #expect(drink.drink.items[1].quantity == "15 ml")
        #expect(drink.drink.alternatives == ["Use 30 ml for a sweeter cup."])
        #expect(drink.drink.tools == ["hand frother"])
        #expect(drink.creator == "@example" && drink.source == source)
        #expect(drink.sourceText.isEmpty && drink.pendingText == nil)
    }

    @Test func suggestionsCannotChangeTheOriginalDoseLocationSelectionOrReceiptIdentity() throws {
        let body = try JSONDecoder().decode(SocialReading.self, from: Data(captured.utf8))
        let proposed = try body.findings(source: source, evidence: parts)
        var local = proposed
        local.recipes[0].drink.items[1].amount = 30
        local.recipes[0].warnings = []
        local.cafes[0].confirmedManually = true
        local.captionRecipe = local.recipes[0].id
        let updated = local.reconciling(proposed)
        #expect(updated.recipes.count == 1)
        #expect(updated.recipes[0].id == local.recipes[0].id)
        #expect(updated.recipes[0].drink == local.recipes[0].drink)
        #expect(updated.cafes == local.cafes)
        #expect(updated.captionRecipe == nil)
        #expect(!updated.recipes[0].warnings.isEmpty)
        #expect(updated.recipes[0].selected == local.recipes[0].selected)
    }

    @Test func aNewRemoteCandidateCanOnlyAskForReviewAndDoesNotBlockOtherItems() throws {
        let body = try JSONDecoder().decode(SocialReading.self, from: Data(captured.utf8))
        let proposed = try body.findings(source: source, evidence: parts)
        let native = SocialFindings(cafes: [SocialCafe(name: "Harbor House", city: "Portland")])
        let updated = native.reconciling(proposed)
        #expect(!updated.incomplete)
        #expect(updated.cafes.count == 2)
        #expect(updated.cafes.first == native.cafes.first)
        #expect(updated.cafes.last?.requiresLocationConfirmation == true)
        #expect(updated.cafes.last?.selectedID == nil)
        #expect(updated.recipes.first?.isCompleteForSocialSave == false)
        #expect(updated.recipes.first?.selected.count == 1)
        let repeated = updated.reconciling(proposed)
        #expect(repeated == updated)
    }

    @Test func visualAndDescriptionGuessesCannotOverrideOrSearchForAnotherBranch() throws {
        let response = captured.replacingOccurrences(of: "Portland", with: "Salem")
        let body = try JSONDecoder().decode(SocialReading.self, from: Data(response.utf8))
        for kind in ["frame", "description"] {
            var samples = parts
            if kind == "description" {
                samples[0] = .init(kind: kind, position: 0, text: "Leaf House / Salem / Pearl District")
            }
            let proposed = try body.findings(source: source, evidence: samples)
            var known = SocialCafe(name: "Leaf House", city: "Portland")
            known.selectedID = "known"
            let updated = SocialFindings(cafes: [known]).reconciling(proposed)
            #expect(updated.cafes.first == known)
            #expect(updated.cafes.last?.city == "Salem")
            #expect(updated.cafes.last?.awaitsLookup == false)
            #expect(updated.cafes.last?.requiresLocationConfirmation == true)
        }
    }

    @Test func aConflictingBatchCannotFileOnItsOwnOrReplaceAPinnedIngredient() throws {
        let body = try JSONDecoder().decode(SocialReading.self, from: Data(captured.utf8))
        let proposed = try body.findings(source: source, evidence: parts)
        var native = proposed
        native.recipes[0].warnings = []
        var batch = try #require(native.recipes.first?.components.first)
        batch.items[0].amount = 4
        let separate = RecipeImport(source: source, drink: batch, asComponent: true)
        let checked = native.reconciling(SocialFindings(recipes: [separate]))
        #expect(checked.recipes.count == 1)
        #expect(checked.recipes.first?.components == native.recipes.first?.components)
        #expect(checked.recipes.first?.warnings.isEmpty == false)

        native.recipes[0].components = []
        native.recipes[0].drink.items[2].componentID = nil
        native.recipes[0].drink.items[2].savedVersionID = UUID()
        native.recipes[0].drink.items.append(RecipePortion(name: batch.name, amount: 1, unit: "tsp"))
        let preserved = native.reconciling(proposed)
        #expect(preserved.recipes[0].components.isEmpty)
        #expect(preserved.recipes[0].drink.items == native.recipes[0].drink.items)
    }

    @Test func invalidReferencesAndLinksCannotBecomeLibraryContent() throws {
        for altered in [captured.replacingOccurrences(of: "\"ref\":2", with: "\"ref\":99"),
                        captured.replacingOccurrences(of: "Leaf House", with: "https://example.org")] {
            let body = try JSONDecoder().decode(SocialReading.self, from: Data(altered.utf8))
            #expect(throws: RecipeImportError.self) { try body.findings(source: source, evidence: parts) }
        }
    }

    @Test func anUncorroboratedServingOrPartialReadIsAlwaysADraft() throws {
        for altered in [captured.replacingOccurrences(of: "15 ml", with: "30 ml"),
                        captured.replacingOccurrences(of: "false", with: "true")] {
            let body = try JSONDecoder().decode(SocialReading.self, from: Data(altered.utf8))
            let result = try body.findings(source: source, evidence: parts)
            #expect(result.recipes.first?.isCompleteForSocialSave == false)
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }
}
#endif
