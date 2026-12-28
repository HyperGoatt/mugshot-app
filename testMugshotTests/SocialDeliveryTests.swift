#if DEBUG
import Foundation
import Testing
@testable import testMugshot

@MainActor
struct SocialDeliveryTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let defaultsName = "social.test." + UUID().uuidString
    let link = "https://www.instagram.com/reel/DemoDrinks"
    static var place: SocialMapPlace {
        .init(id: "place.7", name: "Morning Coffee", address: "Eastside, Austin",
              latitude: 30.2, longitude: -97.7, coffeeCategory: true)
    }

    @Test func foregroundReentryFinishesTheSaveBeforeReopeningTheSameInbox() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("group"))
        let store = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("store"))
        let coordinator = RecipeInboxCoordinator(inbox: inbox, store: store)
        try inbox.activate("guest")
        let next = LocalAccountScope.user(UUID())
        try inbox.socialDirectory(owner: "guest") { _ in
            try #require(inbox.coordinatingHere)
            #expect(throws: RecipeImportError.self) { try inbox.activeOwner() }
            coordinator.activate(next)
            #expect(store.scope != next)
        }
        for _ in 0..<20 where store.scope != next { await Task.yield() }
        #expect(!inbox.coordinatingHere)
        #expect(try inbox.activeOwner() == next.defaultsComponent)
        try inbox.socialDirectory(owner: next.defaultsComponent) { _ in
            coordinator.activate(.guest)
        }
        coordinator.activate(nil)
        await Task.yield()
        #expect(throws: RecipeImportError.self) { try inbox.activeOwner() }
    }

    @Test func twoDrinksSaveOneSharedBatchAndKeepExactVersions() throws {
        let store = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("two"))
        defer { try? FileManager.default.removeItem(at: root) }
        store.activate(.guest)
        let findings = SocialReader.read(source: link, caption: SocialEvidenceTests.sharedBlend)
        try #require(findings.recipes.count == 2)
        let first = try store.accept(findings.recipes[0], owner: .guest)
        let second = try store.accept(findings.recipes[1], owner: .guest)
        let batch = try #require(store.workspace.libraryItems.first { $0.isComponent })
        let latte = try #require(store.workspace.record(first)?.original?.content)
        let coldBrew = try #require(store.workspace.record(second)?.original?.content)
        #expect(latte.ingredients.last?.recipe == batch.reference)
        #expect(coldBrew.ingredients.last?.recipe == batch.reference)
        #expect(latte.ingredients.last?.amount == 10 && coldBrew.ingredients.last?.amount == 15)
        #expect(batch.versions.count == 1 && store.workspace.libraryItems.count == 3)
        let reopened = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("two"))
        reopened.activate(.guest)
        #expect(try reopened.accept(findings.recipes[1], owner: .guest) == second)
        #expect(reopened.workspace.libraryItems.count == 3)
    }

    @Test func aLateCafeReceiptNeverReversesAManualRemoval() throws {
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let data = DataManager(defaults: defaults)
        data.prepareGuestSession()
        let operation = UUID()
        let id = try data.keepSocialCafe(Self.place, owner: .guest, operation: operation)
        data.setCafeState(cafeId: id, isFavorite: false, wantToTry: false)
        let again = DataManager(defaults: defaults)
        again.prepareGuestSession()
        #expect(try again.keepSocialCafe(Self.place, owner: .guest, operation: operation) == id)
        #expect(again.personalLibraryCafes.isEmpty && again.appData.cafes.first?.wantToTry == false)
    }

    @Test func wrongOwnerCannotChangeACafeAndExistingNotesStayPrivate() throws {
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let data = DataManager(defaults: defaults)
        data.prepareGuestSession()
        let original = Cafe(name: "Morning Coffee", address: "Eastside, Austin", isFavorite: true,
                            appleMapsPlaceID: Self.place.id, discoveryNote: "My private reminder")
        data.addCafe(original)
        #expect(throws: RecipeImportError.self) { try data.keepSocialCafe(Self.place, owner: .user(UUID())) }
        #expect(!data.appData.cafes[0].wantToTry)
        let id = try data.keepSocialCafe(Self.place, owner: .guest)
        #expect(id == original.id)
        #expect(try data.keepSocialCafe(Self.place, owner: .guest) == id)
        let next = DataManager(defaults: defaults)
        next.prepareGuestSession()
        #expect(next.appData.cafes.count == 1)
        #expect(next.appData.cafes.first?.discoveryNote == "My private reminder")
        #expect(next.appData.cafes.first?.isFavorite == true)
        #expect(next.appData.cafes.first?.wantToTry == true)
        #expect(next.appData.personalLibraryCafeIDs.contains(id))
        #expect(next.appData.visits.isEmpty)
    }

    @Test func deliveryRecoversFromADrinkCommitBeforeReceiptAndDoesNotRepeatACafe() throws {
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer {
            defaults.removePersistentDomain(forName: defaultsName)
            try? FileManager.default.removeItem(at: root)
        }
        let data = DataManager(defaults: defaults)
        data.prepareGuestSession()
        let store = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("workspace"))
        store.activate(.guest)
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        var findings = SocialReader.read(source: link, caption: SocialEvidenceTests.spice)
        var cafe = SocialCafe(name: "Morning Coffee", tip: "Order the iced latte.")
        cafe.choose(Self.place)
        findings.cafes.append(cafe)
        var ticket = SocialTicket(owner: "guest", source: link, findings: findings)
        ticket.confirm(.selection)
        let before = try inbox.submitSocial(ticket)
        let recipe = try #require(before.findings.recipes.first)
        #expect(recipe.sourceText.isEmpty)
        let id = try store.accept(recipe, owner: .guest)
        let delivery = SocialDelivery(inbox: inbox, recipes: store, data: data)
        let result = try delivery.apply(before, owner: .guest, automatic: false)
        #expect(result.isFinished)
        #expect(result.completed[recipe.id] == id)
        #expect(result.cafeSources.first?.tip == "Order the iced latte.")
        #expect(store.workspace.libraryItems.count == 2)
        #expect(store.workspace.record(id)?.current?.content.equipment.first?.displayName == "Milk frother")
        #expect(store.workspace.record(id)?.current?.content.fields.count == 2)
        #expect(data.appData.cafes.count == 1 && data.appData.visits.isEmpty)
        #expect(data.appData.cafes.first?.discoveryNote == nil)
        #expect(throws: RecipeImportError.self) { try delivery.apply(before, owner: .guest, automatic: true) }
        #expect(store.workspace.attempts.isEmpty)
        #expect(data.appData.cafes.count == 1)
    }

    @Test func checkedAndUncheckedItemsStaySeparateAfterARelaunch() throws {
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer {
            defaults.removePersistentDomain(forName: defaultsName)
            try? FileManager.default.removeItem(at: root)
        }
        let data = DataManager(defaults: defaults)
        data.prepareGuestSession()
        let path = root.appendingPathComponent("workspace")
        let store = HomeRecipeWorkspaceStore(root: path)
        store.activate(.guest)
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        var findings = SocialReader.read(source: link, caption: SocialEvidenceTests.spice)
        let ambiguous = SocialCafe(name: "Morning Coffee")
        let rejected = SocialCafe(name: "Elsewhere")
        findings.cafes = [ambiguous, rejected]
        var ticket = SocialTicket(owner: "guest", source: link, findings: findings)
        ticket.excluded.insert(rejected.id)
        ticket.confirm(.whenReady)
        let queued = try inbox.submitSocial(ticket)
        let delivery = SocialDelivery(inbox: inbox, recipes: store, data: data)
        let waiting = try delivery.apply(queued, owner: .guest, automatic: false)
        #expect(waiting.completed.isEmpty && store.workspace.recipes.isEmpty)
        let partial = try delivery.apply(waiting, owner: .guest, automatic: true)
        #expect(partial.completed.count == 1 && partial.pendingIDs == [ambiguous.id])
        let reopened = HomeRecipeWorkspaceStore(root: path)
        reopened.activate(.guest)
        var latest = try #require(inbox.socialReport(owner: "guest").tickets.first)
        latest.findings.cafes[0].choose(Self.place)
        latest.confirm(.selection)
        latest = try inbox.replaceSocial(latest)
        let next = SocialDelivery(inbox: inbox, recipes: reopened, data: data)
        let result = try next.apply(latest, owner: .guest, automatic: false)
        #expect(result.completed.count == 2 && result.isFinished)
        #expect(reopened.workspace.libraryItems.count == 2)
        #expect(data.appData.cafes.count == 1)
    }
}
#endif
