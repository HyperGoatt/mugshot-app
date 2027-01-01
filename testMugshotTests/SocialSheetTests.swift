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

    @Test func oneStorefrontWithConflictingPostalTownUsesTheVerifiedStreet() throws {
        var pin = SocialCafe(name: place.name, city: "Colonie", area: "Albany")
        pin.tag = .init(street: "102 Oak Ln", district: "", alternateName: nil)
        pin.requiresLocationConfirmation = true
        var caption = SocialCafe(name: place.name, city: "Albany, NY", tip: "Try the maple latte.")
        caption.requiresLocationConfirmation = true
        caption.resolve([place])
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [pin, caption]))
        ticket.confirm(.review)
        let selection = try #require(ticket.sheetSelection(offering: true))
        #expect(selection.findings.cafes.count == 1)
        #expect(selection.findings.cafes.first?.chosen == place)
        #expect(selection.findings.cafes.first?.tip == caption.tip)
        #expect(selection.pendingIDs == selection.confirmed)
    }

    @Test func secondShareCanConfirmAnExistingRecipeWithoutAcquiringUndo() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink("https://www.instagram.com/reel/EXAMPLE/"))
        let recipe = RecipeImport(source: link.url.absoluteString, drink: .init(name: "Maple latte",
            items: [.init(name: "Milk", amount: 125, unit: "ml")], steps: ["Steam the milk."]))
        var original = SocialTicket(owner: "guest", source: link.url.absoluteString, findings: .init(recipes: [recipe]))
        original.confirm(.review)
        let existing = try inbox.submitSocial(original)
        let reopened = try SocialShareHandoff.begin(link, host: nil, owner: "guest", inbox: inbox)
        #expect(!reopened.ownsRequest)
        #expect(throws: RecipeImportError.self) { try reopened.undo(in: inbox) }
        let choice = try #require(reopened.ticket.sheetSelection(offering: false))
        let saved = try reopened.commit(choice, in: inbox)
        #expect(!saved.ownsRequest)
        #expect(saved.ticket.id == existing.id)
        #expect(saved.ticket.confirmed == [recipe.id])
        #expect(try inbox.socialReport(owner: "guest").tickets == [saved.ticket])
        #expect(throws: RecipeImportError.self) { _ = try reopened.commit(choice, in: inbox) }
    }

    @Test func postalLabelRepairsBothProvidersWithoutSendingTheStreetToMaps() throws {
        let location = ["name": "Copper Finch", "city": "Colonie", "address": "102 Oak Ln, Albany, NY 12203, USA",
                        "ttTypeNameTiny": "Coffee Shop", "category_name": "Cafe"]
        let pin = try #require(SocialCafeTag.read(location, caption: ""))
        let reel = try #require(SocialCafeTag.instagram(location, caption: "")?.cafe)
        for cafe in [pin, reel] {
            #expect(cafe.directoryQuery == "Copper Finch, Albany")
            #expect(cafe.tag?.regionCode == "NY")
            var otherStreet = place
            otherStreet.id = "other-street"
            otherStreet.address = "19 Oak Ln, Albany, NY 12203"
            var wrongState = place
            wrongState.id = "wrong-region"
            wrongState.address = "102 Oak Ln, Albany, OR 97321"
            var copy = cafe
            copy.resolve([wrongState, otherStreet])
            #expect(copy.addressForConfirmation == nil)
            copy.resolve([otherStreet, place])
            #expect(copy.addressForConfirmation == place)
            #expect(copy.chosen == nil)
            let model = SocialCafe(name: place.name, city: "Albany, New York", tip: "Try the cortado.")
            let reconciled = SocialFindings(cafes: [copy]).reconciling(.init(cafes: [model]))
            #expect(reconciled.cafes.count == 1)
            #expect(reconciled.cafes.first?.tip == model.tip)
            #expect(reconciled.cafes.first?.tag == cafe.tag)
        }
        var partial = location
        partial["address"] = "102 Oak Ln, Albany, near the park"
        #expect(SocialCafeTag.read(partial, caption: "")?.city == "Colonie")
    }

    @Test func distinctBranchesManualChoicesAndWeakCluesSurviveMatching() {
        var cafe = SocialCafe(name: place.name, city: "Albany")
        cafe.resolve([place])
        var branch = place
        branch.id = "south"
        branch.address = "42 Park Road, Albany, NY 12203"
        var south = SocialCafe(name: place.name, city: "Albany")
        south.resolve([branch])
        var another = SocialCafe(name: place.name, city: "Albany, NY")
        another.resolve([place])
        var manual = another
        manual.choose(place)
        var pin = SocialCafe(name: place.name, city: "Colonie", area: "Albany")
        pin.tag = .init(street: "12 Oak Lane", district: "", alternateName: nil)
        for extra in [manual, south, pin, SocialCafe(name: place.name, city: "Salem"),
                      SocialCafe(name: place.name)] {
            var ticket = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [cafe, extra]))
            ticket.confirm(.review)
            ticket.combineCafeMatches()
            #expect(ticket.findings.cafes == [cafe, extra])
            if !extra.confirmedManually { #expect(ticket.sheetSelection(offering: true) == nil) }
        }
        var verified = SocialTicket(owner: "guest", source: "", findings: .init(cafes: [cafe, another]))
        verified.confirm(.review)
        verified.combineCafeMatches()
        #expect(verified.findings.cafes.count == 1)
        #expect(verified.readyIDs(automatic: true).isEmpty)
    }

    @Test func verifiedAliasResumesPriorReviewButCannotUndoItOrSaveForAnotherOwner() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/8008"
        var shop = SocialCafe(name: place.name, city: "Albany")
        shop.resolve([place])
        var item = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [shop]))
        item.confirm(.review)
        let original = try inbox.submitSocial(item)
        let link = try #require(SocialPostLink("https://www.tiktok.com/t/REPEAT/"))
        let created = try SocialShareHandoff.begin(link, host: nil, owner: "guest", inbox: inbox)
        let credit = try #require(SocialPreviewCredit(request: link, original: link.url.absoluteString, resolved: source))
        let alias = try created.record(.init(findings: .init(credit: credit), stage: .caption), in: inbox)
        #expect(alias.canContinue && !alias.ownsRequest && alias.ticket == original)
        let choice = try #require(alias.ticket.sheetSelection(offering: true))
        try inbox.activate("user." + UUID().uuidString)
        #expect(throws: RecipeImportError.self) { _ = try alias.commit(choice, in: inbox) }
        try inbox.activate("guest")
        let accepted = try alias.commit(choice, in: inbox)
        #expect(!accepted.ownsRequest && !accepted.canContinue)
        #expect(throws: RecipeImportError.self) { try accepted.undo(in: inbox) }
        #expect(try inbox.socialReport(owner: "guest").tickets == [accepted.ticket])
        #expect(accepted.ticket.sheetSelection(offering: true) == nil)
    }

    @Test func partialReceiptCanFinishTheOtherStopWithoutRefilingTheFirst() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink("https://www.instagram.com/reel/EXPLORE/"))
        var first = SocialCafe(name: "Sparrow Coffee", city: "Albany")
        var elsewhere = place
        elsewhere.id = "south"
        elsewhere.name = first.name
        elsewhere.address = "48 Primrose Lane, Albany, NY 12203"
        first.choose(elsewhere)
        var second = SocialCafe(name: place.name, city: "Albany")
        second.resolve([place])
        var item = SocialTicket(owner: "guest", source: link.url.absoluteString,
                                findings: .init(cafes: [first, second]))
        item.confirm(.selection)
        let submitted = try inbox.submitSocial(item)
        let record = UUID()
        item = submitted
        item.complete(first.id, record: record)
        let partial = try inbox.replaceSocial(item)
        let review = SocialShareHandoff(partial, originated: nil)
        #expect(review.canContinue)
        let choice = try #require(partial.sheetSelection(offering: true))
        let accepted = try review.commit(choice, in: inbox)
        #expect(accepted.ticket.confirmed == [second.id])
        #expect(accepted.ticket.completed == [first.id: record])
        #expect(accepted.ticket.readyIDs(automatic: true) == [second.id])
        #expect(!accepted.ownsRequest)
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
