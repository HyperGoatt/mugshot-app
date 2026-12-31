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

    @Test func regionalShopNameUsesPrimaryCluesAndFindsTheDirectorySpelling() async throws {
        let reading = SocialReading(cafes: [
            .init(name: "Copper Finch Coffee Shop", city: "Albany, New York", area: "", tip: "", refs: [1])
        ], recipes: [], partial: false)
        let found = try reading.findings(source: "", evidence: [
            .init(kind: "caption", position: 0, text: "Copper Finch Coffee • Albany, NY")
        ])
        var cafe = try #require(SocialFindings().reconciling(found).cafes.first)
        #expect(cafe.awaitsLookup)
        var listing = place
        listing.name += " Coffee"
        var terms = [String]()
        let hits = try await SocialMapLookup.matches(for: cafe) { query in
            terms.append(query)
            return query.placeWords == "copper finch coffee albany ny" ? [listing] : []
        }
        cafe.resolve(hits)
        #expect(terms.count == 2)
        #expect(cafe.addressForConfirmation == listing)
        #expect(cafe.chosen == nil)
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [cafe]))
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        #expect(ticket.sheetSelection(offering: true)?.findings.cafes.first?.chosen == listing)
    }

    @Test func retriesUseTheBrandAndKeepEveryLocationConstraint() async throws {
        var clue = SocialCafe(name: "Copper Finch Coffee Shop", city: "Albany, New York", area: "Pine Hills")
        var wrong = place
        wrong.name = "Copper Finch Coffee"
        wrong.address = "102 Oak Lane, Albany, OR 97321"
        wrong.id = "other"
        var terms = [String]()
        let hits = try await SocialMapLookup.matches(for: clue) { query in
            terms.append(query)
            return query.placeWords == "copper finch pine hills albany ny" ? [place, wrong] : [wrong]
        }
        clue.resolve(hits)
        #expect(terms.count == 3)
        #expect(terms.allSatisfy { $0.placeWords.contains("pine hills albany") })
        #expect(clue.addressForConfirmation == place)
        var other = place
        other.id = "second"
        other.name += " Coffee"
        other.address = "110 Hill Road, Albany, NY 12203"
        clue.resolve([place, other])
        #expect(clue.choices.count == 2)
        #expect(clue.addressForConfirmation == nil)
    }

    @Test func aCaptionCanAnchorASingleVisibleStorefrontButCannotInventOne() throws {
        let cafe = SocialReading.Cafe(name: "Juniper Coffee Shop", city: "Richmond, Virginia", area: "",
                                      tip: "", refs: [1])
        let frame = SocialReadingInput(kind: "frame", position: 1, text: "", jpeg: Data([1]))
        func pending(_ first: SocialReadingInput, _ caption: String, multiple: Bool = false) throws -> Bool {
            let reading = SocialReading(cafes: multiple ? [cafe, cafe] : [cafe], recipes: [], partial: false)
            let proposal = try reading.findings(source: "", evidence: [
                first, .init(kind: "caption", position: 0, text: caption)
            ])
            return try #require(proposal.cafes.first).awaitsLookup
        }
        #expect(try pending(frame, "A morning walk here #RichmondVA"))
        #expect(try !pending(frame, "#RichmondVA", multiple: true))
        #expect(try !pending(frame, "#RichmondVAcation"))
        #expect(try !pending(frame, "#RichmondCA"))
        #expect(try !pending(frame, "#RichmondVA • Please don't share the location"))
        #expect(try !pending(.init(kind: "description", position: 1, text: "Juniper Coffee Shop"), "#RichmondVA"))
        #expect(try !pending(.init(kind: "frame", position: 1, text: "Juniperberry"), "#RichmondVA"))
    }

    @Test func aRegionalMatchRequiresBothTheRightCityAndRegion() {
        var cafe = SocialCafe(name: "Copper Finch Coffee Shop", city: "Albany, New York")
        var candidate = place
        candidate.name += " Coffee"
        for address in ["7 Main St, Albany, Oregon 97321", "7 Main St, Albany, OR 97321",
                        "7 Main St, Albany, United States"] {
            candidate.address = address
            cafe.resolve([candidate])
            #expect(cafe.addressForConfirmation == nil)
        }
        candidate.address = "7 Main St, Albany, New York 12203, United States"
        cafe.resolve([candidate])
        #expect(cafe.addressForConfirmation == candidate)
        candidate.coffeeCategory = false
        cafe.resolve([candidate])
        #expect(cafe.addressForConfirmation == nil)
    }

    @Test func aLocationChangeDuringFallbackStopsBeforeAnotherProviderRequest() async {
        let cafe = SocialCafe(name: "Copper Finch Coffee Shop", city: "Albany, New York")
        var requests = 0
        do {
            _ = try await SocialMapLookup.matches(for: cafe) { query in
                try await SocialMapLookup.searchIfCurrent(query, current: { requests < 2 }) { _ in
                    requests += 1
                    return []
                }
            }
            Issue.record("Stale address lookup completed")
        } catch { #expect(error is CancellationError) }
        #expect(requests == 2)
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
