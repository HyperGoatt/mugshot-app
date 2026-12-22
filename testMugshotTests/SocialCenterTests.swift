#if DEBUG
import Foundation
import Testing
@testable import testMugshot

@MainActor
struct SocialCenterTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = "social.test." + UUID().uuidString
    let source = "https://www.tiktok.com/@example/photo/000207"

    private func fixture() throws -> (RecipeInbox, HomeRecipeWorkspaceStore, DataManager) {
        let defaults = try #require(UserDefaults(suiteName: suite))
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let data = DataManager(defaults: defaults)
        data.prepareGuestSession()
        let store = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("workspace"))
        store.activate(.guest)
        return (inbox, store, data)
    }

    private func clean() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func proposal(_ action: SocialTicket.Action) -> SocialTicket {
        let result = SocialReader.read(source: source,
                                       caption: SocialEvidenceTests.roundup + "\n" + SocialEvidenceTests.spice)
        var ticket = SocialTicket(owner: "guest", source: source, findings: result)
        ticket.needsLookup = true
        ticket.confirm(action)
        return ticket
    }

    private var san: SocialMapPlace {
        .init(id: "cafe-s", name: "SAN", address: "Calle 1, Roma Norte, Mexico City",
              latitude: 19.4, longitude: -99.1, coffeeCategory: true)
    }

    @Test func automaticSavesOnlyExactMatchesAndKeepsTheQuestion() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        _ = try inbox.submitSocial(proposal(.whenReady))
        var queries: [String] = []
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            queries.append(query)
            return [san]
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        let ticket = try #require(center.tickets.first)
        #expect(queries == ["SAN, Roma Norte, Mexico City", "La Macaria, Condesa, Mexico City"])
        #expect(ticket.completed.count == 2)
        #expect(ticket.findings.cafes.map(\.name) == ["La Macaria"])
        #expect(ticket.cafeSources.first?.tip == "Try the Earl Grey matcha latte.")
        #expect(data.appData.cafes.count == 1 && store.workspace.libraryItems.count == 2)
        #expect(data.appData.visits.isEmpty && ticket.needsSync.isEmpty)
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(queries.count == 2 && center.tickets.first == ticket)
        try center.discard(ticket)
        await center.finishCurrentWork()
        #expect(center.tickets.first?.isFinished == true)
    }

    @Test func reviewNeverCommitsAndRetryResumesOnlyFailedLookup() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        _ = try inbox.submitSocial(proposal(.review))
        var attempt = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            attempt += 1
            if attempt == 2 { throw URLError(.notConnectedToInternet) }
            return [san]
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(center.issue != nil && center.tickets.first?.needsLookup == true)
        center.refresh()
        await center.finishCurrentWork()
        #expect(attempt == 3 && center.issue == nil)
        #expect(data.appData.cafes.isEmpty && store.workspace.libraryItems.isEmpty)
        var ticket = try #require(center.tickets.first)
        ticket.confirm(.selection)
        let saved = try center.submit(ticket)
        await center.finishCurrentWork()
        #expect(saved.completed.count == 2)
        #expect(data.appData.cafes.count == 1 && store.workspace.libraryItems.count == 2)
    }

    @Test func previewIsExplicitRunsOnceAndDoesNotOverwriteASavedLinkOnFailure() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        var item = SocialTicket(owner: "guest", source: source, findings: .init())
        item.confirm(.linkOnly)
        _ = try inbox.submitSocial(item)
        var calls = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: { post in
            #expect(post.url.absoluteString == source)
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            return SocialReader.read(source: source, caption: SocialEvidenceTests.spice)
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(calls == 0)
        for expected in 1...2 {
            var current = try #require(center.tickets.first)
            current.requestPreview()
            try center.submit(current)
            await center.finishCurrentWork()
            center.refresh()
            await center.finishCurrentWork()
            #expect(calls == expected)
            #expect(center.tickets.count == 1)
            #expect(center.tickets.first?.id == item.id)
            #expect(center.tickets.first?.previewStatus == (expected == 1 ? .unavailable : .found))
        }
        #expect(center.tickets.first?.findings.recipes.count == 1)
        #expect(store.workspace.libraryItems.isEmpty)
    }

    @Test func signOutDuringAPreviewDiscardsTheResult() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        var item = SocialTicket(owner: "guest", source: source, findings: .init())
        item.requestPreview()
        let before = try inbox.submitSocial(item)
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: { _ in
            try inbox.activate(nil)
            return SocialReader.read(source: source, caption: SocialEvidenceTests.spice)
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        center.activate(nil)
        #expect(center.tickets.isEmpty && store.workspace.libraryItems.isEmpty)
        try inbox.activate("guest")
        #expect(try inbox.socialReport(owner: "guest").tickets.first == before)
    }

    @Test func signOutDuringLookupPreventsLateDelivery() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let before = try inbox.submitSocial(proposal(.whenReady))
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { _ in
            try inbox.activate(nil)
            return [san]
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        center.activate(nil)
        #expect(center.tickets.isEmpty && center.issue == nil)
        #expect(data.appData.cafes.isEmpty && store.workspace.libraryItems.isEmpty)
        try inbox.activate("guest")
        #expect(try inbox.socialReport(owner: "guest").tickets.first == before)
    }

    @Test func offlineCafeSurvivesSnapshotAndSyncKeepsTheOwnersRemoval() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let id = UUID()
        let scope = LocalAccountScope.user(id)
        try inbox.activate(scope.defaultsComponent)
        data.preserveAuthenticatedAccountScope(userID: id)
        store.activate(scope)
        var cafe = SocialCafe(name: san.name)
        cafe.choose(san)
        var ticket = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init(cafes: [cafe]))
        ticket.confirm(.selection)
        _ = try inbox.submitSocial(ticket)
        var attempts = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, sync: { _, user in
            #expect(user == id)
            attempts += 1
            throw URLError(.notConnectedToInternet)
        })
        center.activate(scope)
        await center.finishCurrentWork()
        #expect(center.issue != nil && attempts == 1)
        let retry = DataManager(defaults: try #require(UserDefaults(suiteName: suite)))
        retry.preserveAuthenticatedAccountScope(userID: id)
        retry.applyRemoteCafeStates([])
        let saved = try #require(retry.personalLibraryCafes.first)
        #expect(saved.wantToTry)
        retry.setCafeState(cafeId: saved.id, isFavorite: false, wantToTry: false)
        let reopened = SocialImportCenter(inbox: inbox, store: store, data: retry, sync: { _, _ in attempts += 1 })
        reopened.activate(scope)
        await reopened.finishCurrentWork()
        #expect(attempts == 1)
        #expect(retry.personalLibraryCafes.isEmpty && reopened.tickets.first?.needsSync.isEmpty == true)
    }

    @Test func eventualSyncHasOneReceiptAndDoesNotOverrideLaterServerChanges() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let user = UUID()
        let scope = LocalAccountScope.user(user)
        try inbox.activate(scope.defaultsComponent)
        data.preserveAuthenticatedAccountScope(userID: user)
        store.activate(scope)
        var cafe = SocialCafe(name: san.name)
        cafe.choose(san)
        var ticket = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init(cafes: [cafe]))
        ticket.confirm(.selection)
        _ = try inbox.submitSocial(ticket)
        var sent = [UUID]()
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, sync: { saved, account in
            #expect(account == user)
            sent.append(saved.id)
            if sent.count == 1 { throw URLError(.networkConnectionLost) }
        })
        center.activate(scope)
        await center.finishCurrentWork()
        #expect(center.tickets.first?.needsSync == [san.id])
        center.refresh()
        await center.finishCurrentWork()
        center.refresh()
        await center.finishCurrentWork()
        #expect(sent.count == 2 && Set(sent).count == 1)
        #expect(center.issue == nil && center.tickets.first?.needsSync.isEmpty == true)
        data.applyRemoteCafeStates([])
        #expect(data.appData.cafes.first?.wantToTry == false)
        data.applyPersonalMapSnapshot(.init(pins: [], cafeStates: []), for: user)
        #expect(data.personalLibraryCafes.isEmpty)
    }

    @Test func onlyExplicitFilesAreReadAndClearedAfterExtraction() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let input = root.appendingPathComponent("fixture.mov")
        try Data("test movie".utf8).write(to: input)
        var ticket = SocialTicket(owner: "guest", source: "", findings: .init())
        ticket.media = .movie
        ticket.confirm(.whenReady)
        let request = try inbox.submitSocial(ticket, movie: input)
        let staged = try inbox.socialMovie(request)
        var reads = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readMovie: { file in
            #expect(file == staged)
            reads += 1
            return .init(evidence: [.init(kind: .frame, position: 0, text: SocialEvidenceTests.spice)])
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(reads == 1)
        #expect(!FileManager.default.fileExists(atPath: staged.path))
        #expect(FileManager.default.fileExists(atPath: input.path))
        var next = try #require(center.tickets.first)
        let draft = try #require(next.findings.recipes.first)
        #expect(!draft.warnings.isEmpty && draft.sourceText.isEmpty && next.media == nil)
        #expect(next.completed.isEmpty && store.workspace.libraryItems.isEmpty)
        next.reviewed.insert(draft.id)
        next.confirm(.selection)
        try center.submit(next)
        await center.finishCurrentWork()
        #expect(reads == 1 && center.tickets.first?.isFinished == true)
        #expect(store.workspace.libraryItems.count == 2)
    }

    @Test func cafeUploadContainsOnlyMembership() throws {
        let body = try JSONEncoder().encode(SocialCafeMembership(userID: UUID(), cafeID: UUID()))
        let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(fields.keys) == ["user_id", "cafe_id", "want_to_try"])
        #expect(fields["want_to_try"] as? Bool == true)
    }
}
#endif
