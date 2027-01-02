#if DEBUG
import Foundation
import Testing
import UIKit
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

    @Test func savedCoversRestoreFromDiskWithoutFetchingOrCrossingAccounts() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        var cafe = SocialCafe(name: san.name)
        cafe.choose(san)
        var post = SocialTicket(owner: "guest", source: "https://www.instagram.com/reel/Example",
                                findings: .init(cafes: [cafe]))
        var recipe = SocialTicket(owner: "guest", source: source,
                                  findings: SocialReader.read(source: source, caption: SocialEvidenceTests.spice))
        post.confirm(.selection)
        recipe.confirm(.selection)
        let center = SocialImportCenter(inbox: inbox, store: store, data: data)
        center.activate(.guest)
        await center.finishCurrentWork()
        let files = PrivateCoverFiles(root: store.directory(.guest))
        let gallery = SocialPosterGallery(center: center, store: store, data: data, fetchPreview: { _ in
            Issue.record("Reopening a cover must not contact the post provider")
            throw URLError(.notConnectedToInternet)
        }, rank: { samples, _ in [samples[.creator], samples[.preview]].compactMap { $0 } })
        func jpeg(_ color: UIColor) throws -> Data {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 300)).image { ctx in
                color.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 300))
            }
            return try #require(image.jpegData(compressionQuality: 0.75))
        }
        let first = try jpeg(.blue), chosen = try jpeg(.orange)
        for input in [post, recipe] {
            let samples = try #require(gallery.collect(for: input))
            samples.offer(first, at: .creator)
            samples.offer(chosen, at: .preview)
            try center.submit(input)
            await center.finishCurrentWork()
            let ticket = try #require(center.tickets.first { $0.id == input.id })
            let origin = try #require(SocialPosterOrigin(ticket: ticket, owner: .guest))
            let key = origin.target
            gallery.filed(ticket, owner: .guest)
            for _ in 0..<100 where gallery.isLoading(key) { try await Task.sleep(for: .milliseconds(20)) }
            #expect(files.poster(key, ticket: ticket.id) == first)
            let second = try #require(gallery.choices(key, owner: .guest).last)
            #expect(gallery.promote(ObjectIdentifier(second), for: key, owner: .guest))
            gallery.clear()
            gallery.request(key, owner: .guest)
            for _ in 0..<100 where gallery.isLoading(key) { try await Task.sleep(for: .milliseconds(20)) }
            #expect(gallery.choices(key, owner: .guest).count == 1)
            #expect(files.poster(key, ticket: ticket.id) == chosen)
            #expect(gallery.choices(key, owner: .user(UUID())).isEmpty)
            if case .cafe(let id) = key {
                data.setCafeState(cafeId: id, isFavorite: false, wantToTry: false)
                #expect(gallery.choices(key, owner: .guest).isEmpty)
            }
            gallery.clear()
            gallery.removeSource(ticket, owner: .guest)
            #expect(files.receipt(for: key) == nil)
            #expect(files.poster(key, ticket: ticket.id) == nil)
            if case .recipe = key {
                let manual = SocialPosterGallery(center: center, store: store, data: data,
                    fetchPreview: { _ in chosen }, rank: { samples, _ in Array(samples.values) })
                manual.request(key, owner: .guest, explicit: true)
                for _ in 0..<100 where manual.isLoading(key) { try await Task.sleep(for: .milliseconds(20)) }
                let preview = try #require(manual.choices(key, owner: .guest).first)
                #expect(manual.displayedCover(key, owner: .guest) == nil)
                #expect(files.receipt(for: key) == nil)
                #expect(manual.promote(ObjectIdentifier(preview), for: key, owner: .guest))
                #expect(manual.displayedCover(key, owner: .guest) != nil)
                #expect(files.poster(key, ticket: ticket.id) == chosen)
            }
        }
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
        #expect(ticket.savedItems.count == 2)
        #expect(ticket.savedItems.contains { $0.name == "SAN" && $0.kind == .cafe })
        #expect(!ticket.savedItems.contains { $0.name == "La Macaria" })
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

    private func pendingVideo(_ inbox: RecipeInbox) throws -> SocialTicket {
        var ticket = SocialTicket(owner: "guest", source: "https://www.instagram.com/reel/Orchard", findings: .init())
        ticket.requestPreview()
        ticket.readOnDevice = true
        return try inbox.submitSocial(ticket)
    }

    @Test(arguments: [true, false])
    func aSecondLinkCanFinishAnInterruptedPostInEitherOrder(successFirst: Bool) async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let now = Date()
        let older = now.addingTimeInterval(-10)
        let direct = "https://www.instagram.com/author/reel/VisitTest"
        let post = try #require(SocialPostLink(direct))
        let credit = try #require(SocialPreviewCredit(request: post, original: direct, resolved: direct))
        func submit(_ code: String, when: Date) throws -> SocialTicket {
            let link = "https://www.instagram.com/share/reel/" + code
            var request = SocialTicket(owner: "guest", source: link, findings: .init(), created: when)
            request.requestPreview()
            request.readOnDevice = true
            return try inbox.submitSocial(request)
        }
        var first = try submit("ColdStart", when: successFirst ? older : now)
        let second = try submit("RepeatPost", when: successFirst ? now : older)
        if successFirst {
            first.interruptRead(first.failedMedia(URLError(.timedOut), verified: credit))
            first = try inbox.replaceSocial(first)
        }
        let interruptedID = first.id
        var reads = [UUID]()
        var queries = [String]()
        let shop = SocialCafe(name: "Grove Street Coffee", city: "Richmond")
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            queries.append(query)
            return [.init(id: "one", name: shop.name, address: "18 Pine St, Richmond",
                          latitude: 37.5, longitude: -77.4, coffeeCategory: true)]
        }, readPost: { ticket, _, _, _ in
            reads.append(ticket.id)
            if ticket.id == interruptedID { throw ticket.failedMedia(URLError(.timedOut), verified: credit) }
            var done = ticket
            done.finishPost(.init(cafes: [shop], credit: credit))
            return (done, .init())
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(reads == (successFirst ? [second.id] : [first.id, second.id]))
        #expect(queries == [shop.query])
        #expect(center.issue == nil && center.processing.isEmpty && center.activity.isEmpty)
        let saved = try #require(center.tickets.first)
        #expect(saved.id == first.id && saved.action == .review && !saved.needsLookup)
        #expect(saved.findings.cafes.first?.choices.count == 1 && saved.completed.isEmpty)
        #expect(try inbox.socialReport(owner: "guest").tickets == [saved])
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(center.tickets == [saved] && queries.count == 1)
    }

    @Test(arguments: [false, true], [false, true])
    func anAliasCannotRestoreARejectedStopDuringARecovery(allPlaces: Bool, hasDrink: Bool) async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let source = "https://www.instagram.com/author/reel/FirstVisit"
        let post = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: post, original: source, resolved: source))
        let wrong = SocialCafe(name: "Cloud Parade Cafe", city: "West Harbor")
        let other = SocialCafe(name: "Breezy Coffee", city: "West Harbor")
        var first = SocialTicket(owner: "guest", source: source,
            findings: .init(cafes: [wrong, other], credit: credit, awaitingMedia: true),
            created: Date().addingTimeInterval(-10))
        first.saveWhenReady(continuing: first)
        let pending = try inbox.submitSocial(first)
        let short = "https://www.instagram.com/share/reel/LaterVisit"
        var alias = SocialTicket(owner: "guest", source: short, findings: .init())
        alias.requestPreview()
        alias.readOnDevice = true
        let second = try inbox.submitSocial(alias)
        var queries = [String]()
        var reads = [UUID]()
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            queries.append(query)
            return []
        }, readPost: { ticket, _, _, _ in
            reads.append(ticket.id)
            guard ticket.id == second.id else { throw URLError(.timedOut) }
            let veto = SocialReader.Rejections(cafes: allPlaces, objects: [wrong.name.placeWords])
            var full = hasDrink ? SocialReader.read(source: short,
                caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.") : SocialFindings()
            full.credit = credit
            var done = ticket
            done.finishPost(full, rejected: veto)
            return (done, veto)
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        let saved = try #require(center.tickets.first)
        #expect(saved.id == pending.id && saved.media == nil && saved.valid)
        #expect(saved.action == (allPlaces && !hasDrink ? .linkOnly : .review))
        #expect(saved.findings.cafes.map(\.id) == (allPlaces ? [] : [other.id]))
        #expect(saved.findings.recipes.count == (hasDrink ? 1 : 0))
        #expect(saved.readyIDs(automatic: true).isEmpty && saved.completed.isEmpty)
        let bytes = try JSONEncoder().encode(saved)
        #expect(!String(decoding: bytes, as: UTF8.self).lowercased().contains(wrong.name.placeWords))
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(reads == [second.id] && queries == (allPlaces ? [] : [other.query]))
        #expect(try inbox.socialReport(owner: "guest").tickets == [saved])
    }

    @Test func aCancelledProviderLeavesTheQueuedCaptionAloneWithoutLookingUpTheLocation() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let link = try #require(SocialPostLink("https://www.tiktok.com/t/Morning"))
        let credit = try #require(SocialPreviewCredit(request: link, original: link.url.absoluteString,
                                                     resolved: "https://www.tiktok.com/@guide/video/12345"))
        var first = SocialTicket(owner: "guest", source: link.url.absoluteString,
            findings: .init(cafes: [.init(name: "Sparrow Coffee", city: "Tacoma")], credit: credit))
        first.findings.awaitingMedia = true
        first.needsLookup = true
        var pending = first
        pending.saveWhenReady(continuing: first)
        let original = try inbox.submitSocial(pending)
        let errors: [Error] = [CancellationError(), URLError(.cancelled), RecipeImportError.changedAccount]
        for error in errors {
            var events = [String]()
            let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
                events.append(query)
                return []
            }, readPreview: { _ in
                events.append("preview")
                return .init()
            }, readPost: { _, _, _, _ in
                events.append("movie")
                throw error
            })
            center.activate(.guest)
            await center.finishCurrentWork()
            #expect(events == ["movie"])
            #expect(center.tickets == [original])
            #expect(try inbox.socialReport(owner: "guest").tickets == [original])
            #expect(center.processing.isEmpty && center.activity.isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func aCancelledDeviceProviderCanRetryTheUnchangedShareFromSaved(urlError: Bool) async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let original = try pendingVideo(inbox)
        var attempts = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: { _ in
            Issue.record("A cancelled phone read cannot start another provider.")
            return .init()
        }, readPost: { queued, _, _, progress in
            attempts += 1
            #expect(queued == original)
            progress?(.video)
            if attempts == 1 {
                if urlError { throw URLError(.cancelled) }
                throw CancellationError()
            }
            var finished = queued
            finished.finishPreview(.init())
            return (finished, .init())
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(attempts == 1 && center.tickets == [original])
        #expect(center.processing.isEmpty && center.activity.isEmpty && center.issue == nil)
        #expect(try inbox.socialReport(owner: "guest").tickets == [original])
        var stale = original
        stale.revision += 1
        #expect(center.canRetry(original) && !center.canRetry(stale))
        center.retry(stale)
        await center.finishCurrentWork()
        #expect(attempts == 1)
        center.retry(original)
        center.retry(original)
        await center.finishCurrentWork()
        let result = try #require(center.tickets.first)
        #expect(attempts == 2 && result.id == original.id && result.action == .linkOnly)
        #expect(!center.canRetry(original) && !center.canRetry(result))
        #expect(result.previewStatus == .noDetails && center.processing.isEmpty && center.activity.isEmpty)
        #expect(data.appData.cafes.isEmpty && store.workspace.libraryItems.isEmpty)
    }

    @Test(arguments: [true, false], [true, false])
    func aVerifiedProviderPausePinsTheCreatorAndPostOnRetry(atSearch: Bool, relaunch: Bool) async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let link = try #require(SocialPostLink("https://www.instagram.com/share/reel/UnitTestPauseOnly"))
        func post(_ creator: String, _ code: String) throws -> SocialPublicPost {
            let target = "https://www.instagram.com/\(creator)/reel/\(code)"
            let page = try #require(SocialPostLink(target))
            let credit = try #require(SocialPreviewCredit(request: link, original: link.url.absoluteString, resolved: target))
            return SocialPublicPost(page: page, credit: credit, caption: "private fixture text",
                                    movie: URL(fileURLWithPath: "/never-read.mp4"),
                                    venueToCheck: atSearch ? SocialCafe(name: "Fixture Coffee", city: "Fixture Town") : nil)
        }
        let first = try post("fixture_a", "UnitTestA")
        let changed = try atSearch ? post("fixture_b", "UnitTestA") : post("fixture_a", "UnitTestB")
        var pending = SocialTicket(owner: "guest", source: link.url.absoluteString, findings: .init())
        pending.requestPreview()
        pending.readOnDevice = true
        pending.retainSenderChecks(.init(recipes: true), incomplete: true)
        let original = try inbox.submitSocial(pending)
        var attempts = 0
        var searches = 0
        let read: SocialImportCenter.ReadPost = { queued, inbox, _, progress in
            attempts += 1
            let initial = attempts == 1
            let page = initial ? first : changed
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in
                searches += 1
                throw CancellationError()
            }, inspect: { _ in
                if !initial || atSearch { Issue.record("Opened media after a changed identity or cancelled search") }
                throw URLError(.cancelled)
            })
            _ = try await reader.read(link, owner: queued.owner, inbox: inbox, finalOnly: true,
                                      matching: queued.findings.credit, attempt: queued, progress: progress)
            Issue.record("An interrupted provider supplied a result")
            return nil
        }
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: read)
        center.activate(.guest)
        await center.finishCurrentWork()
        let paused = try #require(try inbox.socialReport(owner: "guest").tickets.first)
        var expected = original
        expected.findings.credit = first.credit
        expected.revision += 1
        try #require(paused == expected)
        #expect(attempts == 1 && searches == (atSearch ? 1 : 0))
        #expect(center.canRetry(paused) && !center.canRetry(original) && !paused.waitingForConnection)
        let retry: SocialImportCenter
        if relaunch {
            center.activate(nil)
            retry = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: read)
            retry.activate(.guest)
        } else {
            retry = center
            retry.retry(paused)
        }
        await retry.finishCurrentWork()
        let held = try #require(try inbox.socialReport(owner: "guest").tickets.first)
        #expect(attempts == 2 && searches == (atSearch ? 1 : 0))
        #expect(held.id == original.id && held.action == .linkOnly && held.findings.credit == first.credit)
        #expect(held.findings.isEmpty && held.previewStatus == .unavailable && !retry.canRetry(held))
        #expect(data.appData.cafes.isEmpty && store.workspace.libraryItems.isEmpty)
    }

    @Test(arguments: [true, false])
    func anInvalidatedReadCannotPinEvenAVerifiedPage(ownerChanged: Bool) async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let original = try pendingVideo(inbox)
        let link = try #require(SocialPostLink(original.source))
        let resolved = "https://www.instagram.com/fixture_a" + link.url.path
        let credit = try #require(SocialPreviewCredit(request: link, original: original.source, resolved: resolved))
        let page = SocialPublicPost(page: link, credit: credit, caption: "", movie: URL(fileURLWithPath: "/never-read.mp4"))
        var reachedMovie = false
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: { queued, inbox, _, _ in
            let reader = SocialDeviceReader(load: { _ in page }, inspect: { _ in
                if ownerChanged { try inbox.activate(nil) }
                else { withUnsafeCurrentTask { $0?.cancel() } }
                throw URLError(.cancelled)
            })
            _ = try await reader.read(link, owner: queued.owner, inbox: inbox, finalOnly: true, attempt: queued) {
                if $0 == .video { reachedMovie = true }
            }
            Issue.record("An invalidated read supplied a result")
            return nil
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        try inbox.activate("guest")
        #expect(reachedMovie && !center.canRetry(original))
        #expect(try inbox.socialReport(owner: "guest").tickets == [original])
    }

    @Test(arguments: [true, false])
    func anUnverifiedOrUnsavedCancellationCarriesNoBinding(queued: Bool) async throws {
        defer { clean() }
        let (inbox, _, _) = try fixture()
        let saved = try pendingVideo(inbox)
        let link = try #require(SocialPostLink(saved.source))
        let attempt = queued ? saved : SocialTicket(owner: "guest", source: saved.source, findings: .init())
        let resolved = "https://www.instagram.com/fixture_a" + link.url.path
        let credit = try #require(SocialPreviewCredit(request: link, original: saved.source, resolved: resolved))
        let page = SocialPublicPost(page: link, credit: credit, caption: "", movie: URL(fileURLWithPath: "/never-read.mp4"))
        let reader = SocialDeviceReader(load: { _ in
            if queued { throw URLError(.cancelled) }
            return page
        }, inspect: { _ in throw URLError(.cancelled) })
        do {
            _ = try await reader.read(link, owner: attempt.owner, inbox: inbox, finalOnly: true, attempt: attempt)
            Issue.record("An interrupted provider supplied a result")
        } catch {
            #expect((error as? URLError)?.code == .cancelled)
            var unchanged = attempt
            let accepted = unchanged.retainVerifiedIdentity(from: error)
            #expect(accepted)
            #expect(unchanged == attempt)
        }
    }

    @Test func aProviderCancellationDoesNotTurnAnAccountFailureIntoARetry() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let original = try pendingVideo(inbox)
        var attempts = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: { _, _, _, _ in
            attempts += 1
            throw RecipeImportError.changedAccount
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        center.retry(original)
        await center.finishCurrentWork()
        #expect(attempts == 1 && center.tickets == [original])
        #expect(center.processing.isEmpty && center.activity.isEmpty)
    }

    @Test func aProviderPauseEndsOnTheNextActivationAndNeverFollowsSignOut() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let original = try pendingVideo(inbox)
        var attempts = 0
        weak var active: SocialImportCenter?
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: { _, _, _, _ in
            attempts += 1
            if attempts == 1 { active?.activate(.guest) }
            throw CancellationError()
        })
        active = center
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(attempts == 1 && center.tickets == [original])
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(attempts == 2 && center.tickets == [original])
        center.activate(nil)
        center.retry(original)
        await center.finishCurrentWork()
        #expect(attempts == 2 && center.tickets.isEmpty)
        #expect(try inbox.socialReport(owner: "guest").tickets == [original])
    }

    @Test func aCaptionHandoffFinishesTheMovieBeforeLookingUpAllStopsExactlyOnce() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let link = try #require(SocialPostLink("https://www.tiktok.com/t/roundup"))
        let credit = try #require(SocialPreviewCredit(request: link, original: link.url.absoluteString,
                                                     resolved: "https://www.tiktok.com/@guide/video/12345"))
        let names = ["Sparrow Coffee", "Vine Roasters", "Anchor House"]
        func clue(_ name: String) -> SocialCafe { .init(name: name, city: "Tacoma", area: "North End") }
        var first = SocialTicket(owner: "guest", source: link.url.absoluteString,
                                 findings: .init(cafes: [clue(names[0])], credit: credit))
        first.findings.awaitingMedia = true
        first.needsLookup = true
        var ticket = first
        ticket.saveWhenReady(continuing: first)
        let pending = try inbox.submitSocial(ticket)
        var events = [String]()
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            let name = String(query.prefix { $0 != "," })
            events.append(name)
            return [.init(id: name, name: name, address: "1 Pacific St, North End, Tacoma",
                          latitude: 47, longitude: -122, coffeeCategory: true)]
        }, readPreview: { _ in
            Issue.record("A deferred movie should stay with its device reader.")
            return .init()
        }, readPost: { queued, _, _, progress in
            progress?(.frames(done: 1, total: 3))
            #expect(queued.id == pending.id && queued.readOnDevice == true)
            events.append("movie")
            var result = queued
            result.finishPost(.init(cafes: names.map(clue), credit: credit))
            return (result, .init())
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(events == ["movie"] + names)
        let saved = try #require(center.tickets.first)
        #expect(saved.id == first.id && saved.isFinished && saved.completed.count == names.count)
        #expect(center.tickets.count == 1 && data.appData.cafes.count == names.count)
    }

    @Test func choosingOnePlaceWhileReadingFilesOnlyThatPlaceOnTheNextLaunch() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let link = try #require(SocialPostLink("https://www.tiktok.com/@example/video/11058"))
        let credit = try #require(SocialPreviewCredit(request: link, original: link.identity, resolved: link.identity))
        let names = ["Copper Gate", "Pine Coffee"]
        func place(_ name: String) -> SocialMapPlace {
            .init(id: name, name: name, address: "22 Main Road, Tacoma",
                  latitude: 47, longitude: -122, coffeeCategory: true)
        }
        var first = SocialTicket(owner: "guest", source: link.identity, findings: .init(
            cafes: names.map { .init(name: $0, city: "Tacoma") }, credit: credit))
        first.findings.awaitingMedia = true
        first.needsLookup = true
        var changed = first
        changed.findings.cafes[0].choose(place(names[0]))
        changed.saveWhenReady(continuing: first)
        _ = try inbox.submitSocial(changed)
        var lookups = [String]()
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            lookups.append(query)
            return [place(names[1])]
        }, readPost: { _, _, _, _ in
            Issue.record("A manual choice cannot silently restart the entire post.")
            return nil
        })
        for _ in 0..<2 {
            center.activate(.guest)
            await center.finishCurrentWork()
        }
        let result = try #require(center.tickets.first)
        #expect(lookups == ["Pine Coffee, Tacoma"])
        #expect(result.savedItems.map(\.name) == [names[0]])
        #expect(result.pendingIDs == [first.findings.cafes[1].id])
        #expect(data.appData.cafes.count == 1 && result.readyIDs(automatic: true).isEmpty)
    }

    @Test func deferredProgressIsTransientAndBelongsToTheRunningReadOnly() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let request = try pendingVideo(inbox)
        var report: SocialDeviceReader.Progress?
        weak var observed: SocialImportCenter?
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPost: { ticket, _, _, progress in
            report = progress
            progress?(.frames(done: 2, total: 8))
            #expect(observed?.activity[request.id]?.fraction == 0.25)
            progress?(.speech)
            #expect(observed?.activity[request.id] == .speech)
            #expect(observed?.activity[request.id]?.fraction == nil)
            var finished = ticket
            finished.finishPreview(.init())
            return (finished, .init())
        })
        observed = center
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(report != nil && center.activity.isEmpty)
        report?(.location)
        #expect(center.activity.isEmpty)
        center.activate(nil)
        report?(.video)
        #expect(center.activity.isEmpty && center.tickets.isEmpty)
    }

    @Test func anOfflineReadSurvivesRelaunchAndRetriesTheSameShareOnce() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let ticket = try pendingVideo(inbox)
        var attempts = 0
        let resolve: SocialImportCenter.ReadPost = { pending, _, _, _ in
            attempts += 1
            #expect(pending.id == ticket.id && pending.readOnDevice == true)
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            var completed = pending
            completed.finishPreview(.init())
            return (completed, .init())
        }
        let noPreview: SocialImportCenter.ReadPreview = { _ in
            Issue.record("A phone request should never switch to a preview provider.")
            return .init()
        }
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: noPreview, readPost: resolve)
        center.activate(.guest)
        center.activate(.guest)
        await center.finishCurrentWork()
        let waiting = try #require(center.tickets.first)
        #expect(waiting.waitingForConnection && waiting.valid && attempts == 1 && center.processing.isEmpty)
        #expect(try inbox.socialReport(owner: "guest").tickets == [waiting])
        let reopened = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: noPreview, readPost: resolve)
        reopened.activate(.guest)
        await reopened.finishCurrentWork()
        reopened.activate(.guest)
        await reopened.finishCurrentWork()
        let result = try #require(reopened.tickets.first)
        #expect(result.id == ticket.id && result.source == ticket.source && result.action == .linkOnly)
        #expect(result.previewStatus == .noDetails && !result.waitingForConnection && result.readOnDevice == nil)
        #expect(result.valid && attempts == 2)
    }

    @Test func repeatedTimeoutsAndPermanentErrorsLeaveAnActionablePrivateLink() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let initial = try pendingVideo(inbox)
        var attempts = 0
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: { _ in
            Issue.record("Unexpected preview")
            return .init()
        }, readPost: { _, _, _, _ in
            attempts += 1
            if attempts <= 2 { throw URLError(.timedOut) }
            throw RecipeImportError.unsupported
        })
        for _ in 0..<3 {
            center.activate(.guest)
            await center.finishCurrentWork()
        }
        var retry = try #require(center.tickets.first)
        #expect(attempts == 2 && retry.action == .linkOnly && retry.canCheckLink)
        #expect(retry.id == initial.id && retry.source == initial.source && retry.previewStatus == .unavailable)
        retry.requestPreview()
        retry.readOnDevice = true
        _ = try center.submit(retry)
        await center.finishCurrentWork()
        center.activate(.guest)
        await center.finishCurrentWork()
        let final = try #require(center.tickets.first)
        #expect(attempts == 3 && final.action == .linkOnly && final.canCheckLink && final.valid)
        #expect(final.readOnDevice == nil && final.source == initial.source && center.processing.isEmpty)
        #expect(data.appData.cafes.isEmpty && store.workspace.libraryItems.isEmpty)
    }

    @Test func reactivationDuringAPreviewRetainsTheReadAndChecksNewShares() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        var first = SocialTicket(owner: "guest", source: source, findings: .init())
        first.requestPreview()
        _ = try inbox.submitSocial(first)
        let second = "https://www.instagram.com/reel/Another"
        var calls = [String]()
        weak var active: SocialImportCenter?
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readPreview: { link in
            calls.append(link.url.absoluteString)
            if calls.count == 1 {
                var later = SocialTicket(owner: "guest", source: second, findings: .init())
                later.requestPreview()
                _ = try inbox.submitSocial(later)
                // Re-enter the same account during cold launch, before
                // the first preview has a chance to return.
                active?.activate(.guest)
                active?.activate(.guest)
                #expect(!Task.isCancelled)
            }
            return .init()
        })
        active = center
        center.activate(.guest)
        await center.finishCurrentWork()
        await center.finishCurrentWork()
        #expect(calls == [source, second])
        #expect(center.tickets.count == 2)
        #expect(center.tickets.allSatisfy { $0.action == .linkOnly && $0.previewStatus == .noDetails })
        #expect(center.processing.isEmpty)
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

    @Test func preflightAndAnalysisAreBoundToOneConfirmedMovieAndTheSameOwner() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let account = UUID()
        let scope = LocalAccountScope.user(account)
        try inbox.activate(scope.defaultsComponent)
        store.activate(scope)
        data.preserveAuthenticatedAccountScope(userID: account)
        let file = root.appendingPathComponent("movie.mov")
        try Data([1, 2, 3]).write(to: file)
        var proposal = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init())
        proposal.media = .movie
        proposal.requestAnalysis = true
        proposal.confirm(.whenReady)
        let ticket = try inbox.submitSocial(proposal, movie: file)
        var checks = 0, reads = 0
        let client = SocialAnalysisClient(eligible: { id in
            #expect(id == account)
            checks += 1
            return true
        }, analyze: { id, job, input in
            #expect(id == account && job == ticket.id)
            #expect(input.count == 1 && input.first?.jpeg == Data([1]))
            reads += 1
            return SocialReading(cafes: [.init(name: "Leaf", city: "Portland", area: "", tip: "", refs: [1])],
                                 recipes: [], partial: true)
        })
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { _ in [] },
                                        readMovie: { _, enabled in
            #expect(enabled)
            return .init(images: [0: Data([1])])
        }, analysis: client)
        center.activate(scope)
        await center.finishCurrentWork()
        center.refresh()
        await center.finishCurrentWork()
        #expect(checks == 1 && reads == 1)
        let result = try #require(center.tickets.first)
        #expect(result.findings.cafes.first?.name == "Leaf" && result.media == nil)
        #expect(result.requestAnalysis == nil && !result.unavailable)
        #expect(result.completed.isEmpty && data.personalLibraryCafes.isEmpty)
    }

    @Test func signingOutDuringEligibilityNeverReadsOrUploadsTheMovie() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let scope = LocalAccountScope.user(UUID())
        try inbox.activate(scope.defaultsComponent)
        store.activate(scope)
        let input = root.appendingPathComponent("fixture.mov")
        try Data([1]).write(to: input)
        var ticket = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init())
        ticket.media = .movie
        ticket.requestAnalysis = true
        ticket.confirm(.whenReady)
        let before = try inbox.submitSocial(ticket, movie: input)
        let client = SocialAnalysisClient(eligible: { _ in
            try inbox.activate(nil)
            return true
        }, analyze: { _, _, _ in
            Issue.record("No analysis may start after a sign out.")
            throw RecipeImportError.unavailable
        })
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readMovie: { _, _ in
            Issue.record("The previous account no longer owns this session.")
            throw RecipeImportError.unavailable
        }, analysis: client)
        center.activate(scope)
        await center.finishCurrentWork()
        try inbox.activate(scope.defaultsComponent)
        #expect(try inbox.socialReport(owner: scope.defaultsComponent).tickets == [before])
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
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, readMovie: { file, images in
            #expect(!images)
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

    @Test func signOutAfterAnEmptyLocationResultStopsTheBroaderSearch() async throws {
        defer { clean() }
        let (inbox, store, data) = try fixture()
        let clue = SocialCafe(name: "Shoreline", city: "Tacoma")
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [clue]))
        ticket.needsLookup = true
        ticket.confirm(.whenReady)
        let before = try inbox.submitSocial(ticket)
        var queries = [String]()
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { query in
            queries.append(query)
            try inbox.activate(nil)
            return []
        })
        center.activate(.guest)
        await center.finishCurrentWork()
        #expect(queries == [clue.query])
        #expect(data.appData.cafes.isEmpty)
        try inbox.activate("guest")
        #expect(try inbox.socialReport(owner: "guest").tickets.first == before)
    }

    @Test func staleManualSearchesNeverStartOrReturnChoices() async throws {
        let original = SocialCafe(name: "Shoreline", city: "Tacoma")
        var row = original
        var query = original.query
        var calls = 0
        func current() -> Bool { row == original && query == original.query }
        let refined = try? await SocialMapLookup.searchIfCurrent(query, current: current) { _ in
            calls += 1
            row.area = "North End"
            return [san]
        }
        #expect(refined == nil && calls == 1)
        let obsolete = try? await SocialMapLookup.searchIfCurrent(query, current: current) { _ in
            calls += 1
            return [san]
        }
        #expect(obsolete == nil && calls == 1)
        row = original
        let superseded = try? await SocialMapLookup.searchIfCurrent(query, current: current) { _ in
            calls += 1
            query += " Coffee"
            return [san]
        }
        #expect(superseded == nil && calls == 2)
        query = original.query
        let accepted = try await SocialMapLookup.searchIfCurrent(query, current: current) { _ in [san] }
        #expect(accepted == [san])
    }
}
#endif
