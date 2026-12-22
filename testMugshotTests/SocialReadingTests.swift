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
