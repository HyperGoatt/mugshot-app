#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialQueueTests {
    let link = "https://www.instagram.com/reel/Abcde"
    let alice = "user." + UUID().uuidString.lowercased()
    let bob = "user." + UUID().uuidString.lowercased()
    let date = Date()
    let store = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    var findings: SocialFindings {
        SocialReader.read(source: link, caption: "📍 Juniper Coffee | Eastside | Austin\nRecipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
    }

    @Test func aRoundupDescribesAllPendingPlacesAndThenJustTheRemainingOne() throws {
        let stops = SocialReader.read(source: link, caption: SocialEvidenceTests.roundup)
        var ticket = SocialTicket(owner: alice, source: link, findings: stops)
        #expect(ticket.title == "SAN + 1 more")
        #expect(ticket.reviewHeading == "2 cafes to try")
        ticket.excluded.insert(try #require(stops.cafes.first).id)
        ticket.confirm(.review)
        #expect(ticket.title == "La Macaria")
        #expect(ticket.reviewHeading == "A cafe to try")
    }

    @Test func repeatShareOnlyResumesAnOwnersExactAvailablePost() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var draft = SocialTicket(owner: alice, source: link, findings: findings)
        draft.confirm(.review)
        let held = try store.submitSocial(draft)
        let tracked = try #require(SocialPostLink("https://instagram.com/morning/reel/Abcde/?igsh=example"))
        #expect(try store.sharedPost(owner: alice, link: tracked) == held)
        let different = try #require(SocialPostLink("https://instagram.com/reel/abcde"))
        #expect(try store.sharedPost(owner: alice, link: different) == nil)
        try store.activate(alice, sharesEnabled: false)
        #expect(throws: RecipeImportError.self) { try store.sharedPost(owner: alice, link: tracked) }
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.sharedPost(owner: alice, link: tracked) }
        #expect(try store.sharedPost(owner: bob, link: tracked) == nil)
    }

    @Test func aRepeatShareNamesOnlyCommittedResultsAndKeepsCreditWhenClearingPendingItems() throws {
        let short = "https://www.tiktok.com/t/fixture"
        let post = "https://www.tiktok.com/@studio/video/9876"
        let request = try #require(SocialPostLink(short))
        var result = SocialReader.read(source: short, caption: SocialEvidenceTests.spice)
        result.credit = SocialPreviewCredit(request: request, original: short, resolved: post)
        result.cafes.append(SocialCafe(name: "Unresolved", city: "Seattle"))
        let recipe = try #require(result.recipes.first)
        var ticket = SocialTicket(owner: alice, source: short, findings: result)
        ticket.reviewed.insert(recipe.id)
        ticket.confirm(.selection)
        ticket.minimize()
        #expect(ticket.savedItems.isEmpty)
        let record = UUID()
        ticket.complete(recipe.id, record: record)
        ticket.complete(recipe.id, record: record)
        #expect(ticket.savedItems.count == 1)
        #expect(ticket.savedItems.first?.name == recipe.drink.name)
        #expect(ticket.savedItems.first?.parts == recipe.selected.map(\.name))
        #expect(!ticket.isFinished && ticket.valid)
        ticket.clearUnfinished()
        #expect(ticket.creator == "@studio" && ticket.matchesPost(post))
        #expect(ticket.isFinished && ticket.findings.recipes.isEmpty)
        let encoded = try JSONEncoder().encode(ticket)
        #expect(try JSONDecoder().decode(SocialTicket.self, from: encoded) == ticket)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("Unresolved"))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("cinnamon"))
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy["savedItemLabels"] = nil
        let earlier = try JSONDecoder().decode(SocialTicket.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(earlier.isFinished && earlier.savedItems.isEmpty && earlier.valid)
    }

    @Test func needsACurrentOwnerAndAnExplicitAction() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        ticket.confirm(.whenReady)
        let first = try store.submitSocial(ticket)
        #expect(try store.submitSocial(ticket) == first)
        var repeatShare = SocialTicket(owner: alice, source: link + "?igsh=tracking", findings: findings)
        repeatShare.confirm(.whenReady)
        #expect(try store.submitSocial(repeatShare).id == first.id)
        #expect(try store.socialReport(owner: alice).tickets.count == 1)
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        #expect(throws: RecipeImportError.self) { try store.socialReport(owner: alice) }
        #expect(try store.socialReport(owner: bob).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(first) }
        try store.activate(alice, sharesEnabled: false)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        try store.activate(alice)
        try store.removeAll(for: alice)
        try store.activate(alice)
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
    }

    @Test func saveWhenReadySeparatesAConfirmedDrinkFromATiedLocation() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let drink = try #require(ticket.findings.recipes.first)
        let cafe = try #require(ticket.findings.cafes.first)
        ticket.confirm(.whenReady)
        let initial = try store.submitSocial(ticket)
        var current = initial
        #expect(current.readyIDs(automatic: false).isEmpty)
        #expect(current.readyIDs(automatic: true) == [drink.id])
        let record = UUID()
        current.complete(drink.id, record: record)
        let one = try store.replaceSocial(current)
        #expect(one.completed == [drink.id:record])
        #expect(one.pendingIDs == [cafe.id])
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(initial) }
        let reopened = try #require(store.socialReport(owner: alice).tickets.first)
        #expect(reopened == one)
        #expect(reopened.findings.recipes.isEmpty)
        #expect(reopened.readyIDs(automatic: true).isEmpty)
        var resolved = reopened
        let place = SocialMapPlace(id: "branch", name: "Juniper Coffee", address: "Eastside, Austin",
                                   latitude: 30.25, longitude: -97.73, coffeeCategory: true)
        resolved.findings.cafes[0].choose(place)
        resolved.confirm(.selection)
        #expect(resolved.readyIDs(automatic: false) == [cafe.id])
        resolved.complete(cafe.id, record: UUID())
        let done = try store.replaceSocial(resolved)
        #expect(done.completed.count == 2 && done.pendingIDs.isEmpty)
        #expect(done.cafeSources.first?.placeID == "branch")
        #expect(try store.socialReport(owner: alice).tickets.first?.isFinished == true)
    }

    @Test func exclusionSurvivesCompletionAndAPartialReadCannotAutoSave() throws {
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let drink = try #require(ticket.findings.recipes.first)
        ticket.excluded.insert(drink.id)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        #expect(!ticket.pendingIDs.contains(drink.id))
        var uncertain = SocialTicket(owner: alice, source: link, findings: findings)
        uncertain.findings.incomplete = true
        uncertain.confirm(.whenReady)
        #expect(uncertain.readyIDs(automatic: true).isEmpty)
        var missing = SocialTicket(owner: alice, source: link, findings: .init())
        missing.confirm(.whenReady)
        #expect(missing.action == nil)
        missing.confirm(.linkOnly)
        #expect(missing.action == .linkOnly && !missing.isFinished)
        #expect(missing.readyIDs(automatic: true).isEmpty)
    }

    @Test func saveWhenReadyHonorsABranchAlreadyChosenBeforeLeaving() throws {
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let cafe = try #require(ticket.findings.cafes.first)
        let place = SocialMapPlace(id: "picked", name: cafe.name, address: "Eastside, Austin",
                                   latitude: 30.25, longitude: -97.73, coffeeCategory: true)
        var unconfirmed = ticket
        ticket.findings.cafes[0].choose(place)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).contains(cafe.id))
        unconfirmed.confirm(.whenReady)
        unconfirmed.findings.cafes[0].choose(place)
        #expect(!unconfirmed.readyIDs(automatic: true).contains(cafe.id))
    }

    @Test func aSeparateCafeSlideDoesNotHoldUpACompleteWrittenRecipe() throws {
        let written = "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice."
        let results = SocialReader.read(source: link, caption: written,
                                        supplemental: [.init(kind: .slide, position: 1, text: "📍 Juniper Coffee | Austin")])
        let drink = try #require(results.recipes.first)
        var ticket = SocialTicket(owner: alice, source: link, findings: results)
        ticket.confirm(.whenReady)
        #expect(ticket.findings.cafes.count == 1)
        #expect(ticket.readyIDs(automatic: true) == [drink.id])
        let second = SocialReader.read(source: link, caption: written, supplemental: [
            .init(kind: .slide, position: 1, text: "Recipe: Iced tea\n3 g black tea\n120 ml water\nSteep and pour.")
        ])
        #expect(second.recipes.count == 2)
        #expect(second.recipes.filter(\.isCompleteForSocialSave).map(\.drink.name) == ["Maple cold brew"])
    }

    @Test func aLongKeptLinkCanStillBecomeAFreshReview() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var linkOnly = SocialTicket(owner: alice, source: link, findings: .init(),
                                    created: Date().addingTimeInterval(-10 * 86_400))
        linkOnly.confirm(.linkOnly)
        var pending = try store.submitSocial(linkOnly)
        pending.findings = findings
        pending.confirm(.review)
        pending = try store.replaceSocial(pending)
        let report = try store.socialReport(owner: alice)
        #expect(report.tickets.first?.id == pending.id)
        #expect(pending.expires > Date().addingTimeInterval(6 * 86_400))
    }

    @Test func exportDistinguishesAnUnusedInboxFromSomebodyElsesRecords() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        #expect(try store.socialExport(owner: alice).tickets.isEmpty)
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        ticket.confirm(.review)
        let saved = try store.submitSocial(ticket)
        let exported = try store.socialExport(owner: alice)
        #expect(exported.unreadable == 0 && exported.tickets == [saved])
        #expect(exported.tickets.first?.findings.recipes.first?.sourceText.isEmpty == true)
        try store.activate(bob)
        #expect(try store.socialExport(owner: bob).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.socialExport(owner: alice) }
        #expect(throws: RecipeImportError.self) { try store.socialReport(owner: alice) }
        try store.activate(alice, sharesEnabled: false)
        #expect(try store.socialExport(owner: alice).tickets == [saved])
        #expect(throws: RecipeImportError.self) { try store.socialExport(owner: "guest") }
    }

    @Test func mediaExpiresIndependentlyAndCannotBeOpenedByTheNextAccount() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var pending = SocialTicket(owner: alice, source: link, findings: .init())
        pending.media = .movie
        pending.confirm(.whenReady)
        let input = store.root.appendingPathComponent("input.mov")
        try Data([17, 2, 3]).write(to: input)
        let current = try store.submitSocial(pending, movie: input)
        let url = try store.socialMovie(current)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.socialMovie(current) }
        try store.activate(alice)
        let later = try store.socialReport(owner: alice, now: current.created.addingTimeInterval(86_401))
        #expect(later.tickets.first?.unavailable == true && later.tickets.first?.media == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try store.socialReport(owner: alice, now: current.expires).tickets.isEmpty)
    }

    @Test func differentCreatorsAndTheSameCafeHaveSeparateRemovableCredits() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate("guest")
        let place = SocialMapPlace(id: "one", name: "Clover Coffee", address: "Eastside, Austin",
                                   latitude: 30, longitude: -97, coffeeCategory: true)
        let record = UUID()
        for number in 1...2 {
            var cafe = SocialCafe(name: place.name, tip: "Order \(number)")
            cafe.choose(place)
            var ticket = SocialTicket(owner: "guest", source: link + String(number), findings: .init(cafes: [cafe]))
            ticket.confirm(.selection)
            ticket = try store.submitSocial(ticket)
            ticket.complete(cafe.id, record: record)
            _ = try store.replaceSocial(ticket)
        }
        let rows = try store.socialReport(owner: "guest").tickets
        try #require(rows.count == 2)
        #expect(Set(rows.flatMap(\.cafeSources).map(\.tip)) == ["Order 1", "Order 2"])
        try store.discardSocial(rows[0])
        #expect(try store.socialReport(owner: "guest").tickets == [rows[1]])
    }

    @Test func staleCallbacksCannotReviveACanceledOrExpiredDraft() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        ticket.confirm(.whenReady)
        let first = try store.submitSocial(ticket)
        try store.discardSocial(first)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(first) }
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
        var second = SocialTicket(owner: alice, source: link, findings: findings)
        second.confirm(.whenReady)
        let another = try store.submitSocial(second)
        let later = date.addingTimeInterval(8 * 86_400)
        #expect(try store.socialReport(owner: alice, now: later).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(another) }
    }
}
#endif
