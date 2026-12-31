#if DEBUG
import Foundation
import Testing
@testable import testMugshot

@MainActor
struct SocialSheetTests {
    private var place: SocialMapPlace {
        .init(id: "north", name: "Copper Finch", address: "102 Oak Lane, Albany, NY 12203, United States",
              latitude: 42.6, longitude: -73.8, coffeeCategory: true, locality: "Albany", district: "Pine Hills")
    }

    @Test func shorterDirectoryNameWithCityAndRegionIsAChoiceOnly() {
        var cafe = SocialCafe(name: "Copper Finch Coffee", city: "Albany, NY", area: "Pine Hills")
        cafe.requiresLocationConfirmation = true
        var unrelated = place
        unrelated.id = "unknown"
        unrelated.name = "Finch"
        var wrongState = place
        wrongState.id = "other"
        wrongState.address = "102 Oak Lane, Albany, OR 97321"
        cafe.resolve([unrelated, wrongState, place])
        #expect(cafe.choices == [place])
        #expect(cafe.chosen == nil)
    }

    @Test func measuresUseNumericAmountsInTheLibrary() {
        let portion = RecipePortion.parse("1/2 C Coconut milk")
        #expect(portion.name == "Coconut milk")
        #expect(portion.amount == 0.5)
        #expect(portion.unit == "cup")
        #expect(RecipePortion.parse("220°C oven").unit != "cup")
    }

    @Test func moreThanOneBranchMeansNoDefaultSave() {
        var cafe = SocialCafe(name: "Copper Finch Coffee", city: "Albany, NY", area: "Pine Hills")
        var second = place
        second.id = "south"
        second.address = "14 Elm Street, Albany, NY 12203"
        cafe.resolve([second, place])
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [cafe]))
        ticket.confirm(.whenReady)
        #expect(ticket.sheetSelection(offering: true) == nil)
        ticket.findings.cafes[0].choose(second)
        let decision = ticket.sheetSelection(offering: false)
        #expect(decision?.findings.cafes.first?.chosen == second)
        #expect(decision?.sheetSaveLabel == "Save to Want to Try")
    }

    @Test func queryFallsBackOnceAndSingleVisibleAddressNeedsATap() async throws {
        let clue = SocialCafe(name: "Copper Finch Coffee", city: "Albany, NY", area: "Pine Hills")
        var queries = [String]()
        let results = try await SocialMapLookup.matches(for: clue) { query in
            queries.append(query)
            return queries.count == 1 ? [] : [place]
        }
        #expect(queries == ["Copper Finch Coffee, Pine Hills, Albany, NY", "copper finch, Pine Hills, Albany, NY"])
        var resolved = clue
        resolved.resolve(results)
        #expect(resolved.addressForConfirmation == place)
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [resolved]))
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        #expect(ticket.sheetSelection(offering: false) == nil)
        let choice = try #require(ticket.sheetSelection(offering: true))
        #expect(choice.readyIDs(automatic: true) == [resolved.id])
        #expect(choice.findings.cafes.first?.confirmedManually == true)
    }

    @Test func anUncertainDrinkIsConfirmedOnlyTogetherWithItsRequiredPart() throws {
        let batch = RecipePart(name: "Pear syrup", items: [.init(name: "Pear", amount: 1)], steps: ["Simmer."])
        let draft = RecipeImport(drink: RecipePart(name: "Pear latte", items: [
            .init(name: batch.name, amount: 1, unit: "tbsp", componentID: batch.id)
        ], steps: ["Stir."]), components: [batch], warnings: ["Check the steps."])
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init(recipes: [draft], incomplete: true))
        ticket.confirm(.review)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        let choice = try #require(ticket.sheetSelection(offering: true))
        #expect(choice.sheetSaveLabel == "Save to Recipes")
        #expect(choice.readyIDs(automatic: true) == [draft.id])
        ticket.findings.recipes[0].components[0].included = false
        #expect(ticket.sheetSelection(offering: true) == nil)
    }
}
#endif
