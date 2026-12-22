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
