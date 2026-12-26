#if DEBUG
import Foundation
import SwiftUI
import CryptoKit
import Testing
@testable import testMugshot

struct SocialPostReaderTests {
    private let short = "https://www.tiktok.com/t/TinyCode"
    private let canonical = "https://www.tiktok.com/@tester/video/123"
    private var permit: SocialPostReader.Post {
        .init(source: short, canonical: canonical, key: Data(repeating: 7, count: 32))
    }

    private func settings(_ posts: [SocialPostReader.Post],
                          expires: TimeInterval = Date.now.timeIntervalSince1970 + 60) -> SocialPostReader {
        .init(session: UUID(), expires: expires, posts: posts)
    }

    private func sharedSettings() -> SocialPostReader {
        var session = settings([])
        session.shared = .init(key: Data(repeating: 11, count: 32), lookupKey: Data(repeating: 12, count: 32))
        return session
    }

    @Test func sharedVideoModeRequiresASeparatePairingAndAnExplicitShare() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let reader = sharedSettings()
        #expect(reader.valid && !settings([]).valid)
        var mixed = settings([permit])
        mixed.shared = reader.shared
        #expect(!mixed.valid)
        let id = UUID()
        try JSONEncoder().encode(reader).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: "guest", from: root)

        for path in ["instagram.com/reels/Case_User-4/?igsh=private", "www.instagram.com/artist/reel/NewCode",
                     "www.instagram.com/share/reel/copy", "www.tiktok.com/t/otherCode",
                     "vm.tiktok.com/shared", "vt.tiktok.com/shared", "www.tiktok.com/@somebody/video/3928"] {
            var ticket = SocialTicket(owner: "guest", source: "https://" + path, findings: .init())
            #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: false) == nil)
            #expect(SocialPostRequest(ticket, inbox: inbox, directShare: true, allowDevice: false) != nil)
            ticket.requestPreview()
            #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: false) == nil)
            ticket.sharedReadSession = UUID()
            #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: false) == nil)
            ticket.sharedReadSession = reader.session
            let pending = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
            #expect(pending.valid && SocialPostRequest(pending, inbox: inbox, allowDevice: false) != nil)
            ticket.finishPreview(nil)
            #expect(ticket.sharedReadSession == nil)
        }
        for path in ["instagram.com/p/Still", "instagram.com/tv/movie", "instagram.com/share/p/Still",
                     "instagram.com/stories/name/9", "www.tiktok.com/@tester/photo/123",
                     "instagram.com.evil.test/reel/Case", "example.org/something", "instagram.com/artist"] {
            let ticket = SocialTicket(owner: "guest", source: "https://" + path, findings: .init())
            #expect(SocialPostRequest(ticket, inbox: inbox, directShare: true, allowDevice: false) == nil)
        }
    }

    @Test func anUnlistedReelUsesAnEncryptedRequestAndAnAuthenticatedReply() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let reader = sharedSettings()
        let access = try #require(reader.shared)
        let id = UUID()
        try JSONEncoder().encode(reader).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: "guest", from: root)
        let link = try #require(SocialPostLink("https://www.instagram.com/reels/AnotherReel/?igsh=tracking"))
        let target = try #require(SocialPostLink("https://www.instagram.com/reel/AnotherReel"))
        let token = access.token(for: link)
        #expect(access.token(for: target) == token)
        let different = try #require(SocialPostLink("https://www.instagram.com/reel/anotherreel"))
        #expect(token != access.token(for: different))
        let folder = reader.exchange(in: inbox)
        let pending = Task { try await reader.read(link, owner: "guest", inbox: inbox, wait: 4, finalOnly: false) }
        for _ in 0..<100 {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            if names.contains(where: { $0.hasSuffix(".ask") }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let request = try #require(files.first { $0.hasSuffix(".ask") })
        let packet = try Data(contentsOf: folder.appendingPathComponent(request))
        #expect(request.hasPrefix(token + "-") && !request.contains("Reel"))
        #expect(!String(decoding: packet, as: UTF8.self).contains("instagram"))
        let payload = try access.open(packet, session: reader.session, name: request)
        #expect(String(decoding: payload, as: UTF8.self) == link.identity)
        #expect(throws: (any Error).self) { try access.open(packet, session: UUID(), name: request) }
        let reply = token + "-result.box"
        #expect(throws: (any Error).self) { try access.open(packet, session: reader.session, name: reply) }
        let json = try JSONSerialization.data(withJSONObject: [
            "canonical": "https://www.instagram.com/guide/reel/AnotherReel",
            "state": "ready", "caption": "Orchard Tea:* 150 ml tea* 10 ml honey* stir well",
            "frames": [], "sampled": 6, "seconds": 11.0, "speech": "", "partial": false
        ])
        let answer = try access.seal(json, session: reader.session, name: reply)
        try answer.write(to: folder.appendingPathComponent(reply))
        let result = try await pending.value
        #expect(result?.stage == .video && result?.findings.credit?.handle == "@guide")
        #expect(result?.findings.recipes.first?.drink.items.count == 2)
        let wrong = try #require(SocialPostLink("https://www.instagram.com/reel/WrongClip"))
        let other = access.token(for: wrong) + "-result.box"
        try access.seal(json, session: reader.session, name: other).write(to: folder.appendingPathComponent(other))
        await #expect(throws: RecipeImportError.self) {
            try await reader.read(wrong, owner: "guest", inbox: inbox, wait: 1, finalOnly: false)
        }
        try inbox.activate("user." + UUID().uuidString)
        await #expect(throws: RecipeImportError.self) {
            try await reader.read(link, owner: "guest", inbox: inbox, wait: 1, finalOnly: false)
        }
    }

    @Test @MainActor func sharedVideoWithoutAMatchKeepsTheCheckedStateSeparateFromAConnectionFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let reader = sharedSettings()
        let access = try #require(reader.shared)
        let id = UUID()
        try JSONEncoder().encode(reader).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: "guest", from: root)
        let ticket = SocialTicket(owner: "guest", source: short, findings: .init())
        let link = try #require(SocialPostLink(ticket.source))
        let request = try #require(SocialPostRequest(ticket, inbox: inbox, directShare: true, allowDevice: false))
        let name = access.token(for: link) + "-result.box"
        let json = try JSONSerialization.data(withJSONObject: [
            "canonical": canonical, "state": "ready", "caption": "Good morning!",
            "frames": [], "sampled": 4, "seconds": 9.0, "speech": "A beautiful day.", "partial": false
        ])
        let packet = try access.seal(json, session: reader.session, name: name)
        try packet.write(to: reader.exchange(in: inbox).appendingPathComponent(name))
        let result = try await request.resolve(ticket, wait: 1)
        #expect(result?.reading?.stage == .video)
        #expect(result?.ticket.canCheckLink == true)
        #expect(try inbox.socialReport(owner: "guest").tickets.isEmpty)

        var deferred = ticket
        deferred.requestPreview()
        deferred.sharedReadSession = reader.session
        let resumed = try await request.resolve(deferred, wait: 1)
        #expect(resumed == nil)
        deferred.finishPreview(nil)
        #expect(deferred.action == .linkOnly && deferred.sharedReadSession == nil)
    }

    @Test func aPendingPublicReadDoesNotSwitchToAnOldShortLink() throws {
        let link = try #require(SocialPostLink(short))
        var prior = SocialTicket(owner: "guest", source: short, findings: .init())
        prior.confirm(.linkOnly)
        prior.findings.credit = try #require(SocialPreviewCredit(request: link, original: short, resolved: canonical))
        var current = SocialTicket(owner: "guest", source: canonical, findings: .init())
        current.requestPreview()
        current.sharedReadSession = UUID()
        current.inheritBookmark(prior)
        #expect(current.source == canonical && current.valid)
        current.clearUnfinished()
        #expect(current.sharedReadSession == nil)
    }

    @Test @MainActor func correctedReviewUsesOnlyTheSameLocalMovieAndNeverReplacesAnEdit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let reader = sharedSettings()
        let access = try #require(reader.shared)
        let id = UUID()
        try JSONEncoder().encode(reader).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: "guest", from: root)
        let link = try #require(SocialPostLink(short))
        let name = access.token(for: link) + "-result.box"
        let caption = "Honey Latte. For one glass: - 100 ml milk - 1 tsp honey 1. Steam the milk. 2. Stir in honey."
        let json = try JSONSerialization.data(withJSONObject: [
            "canonical": canonical, "state": "ready", "caption": caption,
            "frames": [], "sampled": 4, "seconds": 9.0, "speech": "", "partial": false
        ])
        let packet = try access.seal(json, session: reader.session, name: name)
        let dir = reader.exchange(in: inbox)
        var broken = RecipeImport(source: short, creator: "@tester", drink: .init(name: "honey latte",
            items: [.init(name: "Full recipe in the caption"), .init(name: "My favorite recipe")],
            steps: ["A little of this."]))
        func cached(_ draft: RecipeImport) -> RecipeImport? {
            inbox.cachedCorrection(for: draft, owner: "guest")
        }
        #expect(cached(broken) == nil)
        try packet.write(to: dir.appendingPathComponent(name))
        let repair = try #require(cached(broken))
        #expect(repair.drink.items.map(\.quantity) == ["100 ml", "1 tsp"])
        #expect(repair.drink.steps.count == 2 && repair.creator == broken.creator)
        let evidence = SocialFindings(recipes: [broken], incomplete: true)
        var review = SocialTicket(owner: "guest", source: short, findings: evidence)
        review.confirm(.review)
        review = try inbox.submitSocial(review)
        var changed = review
        changed.findings.recipes[0].drink.steps = ["My new method"]
        changed.previewCorrection(repair, replacing: broken)
        #expect(changed.findings.recipes[0].drink.steps == ["My new method"])
        review.previewCorrection(repair, replacing: broken)
        #expect(review.captionForConfirmation?.id == broken.id)
        #expect(review.readyIDs(automatic: true).isEmpty)
        #expect(try inbox.socialReport(owner: "guest").tickets.first?.findings == evidence)
        var workspace = HomeRecipeWorkspace()
        var content = try broken.drink.content(in: workspace, type: .drink, source: short, creator: "@tester")
        content.notes = "Keep my note"
        let record = HomeRecipeRecord(versions: [.init(content: content)])
        workspace.recipes.append(record)
        let edit = try #require(record.correction(in: inbox, owner: "guest"))
        #expect(workspace.recipes == [record])
        try HomeRecipeWorkspaceStore.stageRecipe(edit, in: &workspace)
        let saved = try #require(workspace.record(record.id))
        #expect(workspace.recipes.count == 1 && saved.versions.count == 2)
        #expect(saved.original?.content == content && saved.current?.content.notes == content.notes)
        #expect(saved.current?.content.ingredients.map(\.amount) == [100, 1])
        #expect(saved.current?.content.sourceURL == short && saved.current?.content.creatorCredit == "@tester")
        #expect(saved.correction(in: inbox, owner: "guest") == nil)
        #expect(throws: HomeRecipeWorkspaceError.self) {
            try HomeRecipeWorkspaceStore.stageRecipe(edit, in: &workspace)
        }
        broken.drink.items[0] = .init(name: "milk", amount: 65, unit: "ml")
        #expect(cached(broken) == nil)
        broken.drink.items[0] = .init(name: "Follow for more drinks")
        broken.drink.name = "Other tea"
        #expect(cached(broken) == nil)
        broken.drink.name = "honey latte"
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).allSatisfy { !$0.hasSuffix(".ask") })
        try inbox.activate("user." + UUID().uuidString)
        #expect(cached(broken) == nil)
    }

    @Test func earlyConfirmationKeepsMatchedSpeechWithoutReplacingAnEditOrAmount() throws {
        let link = try #require(SocialPostLink(short))
        let caption = """
        Recipe for Orchard Syrup:
        - 1 cup water
        - 1 cup sugar
        Simmer and let cool to the side
        - 1 tsp pear extract
        - 2 tsp orange blossom water
        """
        func read(_ phrase: String?) throws -> SocialPostReader.Reading {
            let bytes = try JSONSerialization.data(withJSONObject: [
                "state": phrase == nil ? "caption" : "ready", "canonical": canonical,
                "caption": caption, "frames": [], "speech": phrase ?? "",
                "partial": false, "sampled": 3, "seconds": 10.0
            ])
            return try #require(try permit.decode(bytes, for: link))
        }
        let first = SocialTicket(owner: "guest", source: short, findings: try read(nil).findings)
        let recipe = try #require(first.captionForConfirmation)
        let movie = try read("Let it cool before you add one teaspoon of pear extract and two teaspoons of orange blossom water.")
        var tapped = first
        tapped.confirmCaption(recipe.id, checking: recipe)
        tapped.minimize()
        #expect(tapped.valid && tapped.checkingConfirmedRecipe)
        #expect(tapped.readyIDs(automatic: true).isEmpty)
        var reopened = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(tapped))
        reopened.finishConfirmedVideo(movie)
        reopened.finishConfirmedVideo(movie)
        #expect(reopened.findings.recipes.first?.drink.steps == ["Simmer and let cool to the side", "Once cool, add pear extract and orange blossom water."])
        #expect(reopened.readyIDs(automatic: true) == [recipe.id])
        #expect(reopened.valid && !reopened.checkingConfirmedRecipe)

        var edited = first
        edited.findings.recipes[0].drink.steps = ["My method"]
        edited.confirmCaption(recipe.id, checking: recipe)
        edited.finishConfirmedVideo(movie)
        #expect(!edited.checkingConfirmedRecipe && edited.readyIDs(automatic: true) == [recipe.id])
        #expect(edited.findings.recipes[0].drink.steps == ["My method"])

        var offline = tapped
        offline.finishConfirmedVideo(nil)
        #expect(!offline.checkingConfirmedRecipe && offline.readyIDs(automatic: true) == [recipe.id])
        #expect(offline.findings.recipes.first?.drink.steps.count == 1)

        var conflict = tapped
        conflict.finishConfirmedVideo(try read("Let it cool before you add two teaspoons of pear extract."))
        #expect(conflict.readyIDs(automatic: true).isEmpty && conflict.action == .review)
        #expect(conflict.valid && conflict.findings.recipes.first?.drink.items[2].amount == 1)
        var different = tapped
        var changed = movie.findings
        changed.recipes[0].drink.items[2].amount = 8
        different.finishConfirmedVideo(.init(findings: changed, stage: .video))
        #expect(different.action == .review && different.findings.recipes.first?.drink.steps.count == 1)
    }

    @Test func accessIsTimeLimitedAndMatchesOnlyTheApprovedPost() throws {
        let first = try #require(SocialPostLink(short + "/?tracking=unused"))
        let destination = try #require(SocialPostLink(canonical))
        let fresh = try #require(SocialPostLink("https://vm.tiktok.com/Next"))
        let other = try #require(SocialPostLink("https://www.tiktok.com/@tester/video/124"))
        let session = settings([permit])
        #expect(session.post(for: first) == permit)
        #expect(session.post(for: destination) == permit)
        #expect(session.post(for: fresh) == nil)
        #expect(session.post(for: other) == nil)
        #expect(session.post(for: fresh, resolved: destination) == permit)
        #expect(session.post(for: first, resolved: other) == nil)
        #expect(session.post(for: other, resolved: destination) == nil)
        #expect(settings([permit, permit]).post(for: first) == nil)
        #expect(settings([permit], expires: 0).post(for: first) == nil)
        let invalid = SocialPostReader.Post(source: short, canonical: canonical, key: Data([1]))
        #expect(settings([invalid]).post(for: first) == nil)
    }

    @Test func pairedRequestsUseOnlyAnApprovedSlotAndDiscardWrongSessions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let owner = "guest"
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate(owner)
        let session = settings([permit])
        let id = UUID()
        let input = root.appendingPathComponent("MugshotReader-\(id.uuidString).pair")
        try JSONEncoder().encode(session).write(to: input)
        _ = try inbox.acceptReader(id, owner: owner, from: root)
        let group = session.exchange(in: inbox)
        let link = try #require(SocialPostLink(short))
        let early = try JSONSerialization.data(withJSONObject: [
            "state": "caption", "canonical": canonical,
            "caption": "Honey Tea:* 120 ml tea* 1 tsp honey* stir together"
        ])
        let body = try AES.GCM.seal(early, using: SymmetricKey(data: permit.key),
                                    authenticating: session.context(slot: 0))
        let sealed = try #require(body.combined)
        #expect(try session.open(sealed, slot: 0) == early)
        #expect(throws: (any Error).self) { try settings([permit]).open(sealed, slot: 0) }
        #expect(throws: (any Error).self) { try session.open(Data(sealed.dropLast()), slot: 0) }
        #expect(throws: (any Error).self) { try session.open(sealed, slot: 2) }
        let read = Task {
            try await session.read(link, owner: owner, inbox: inbox, wait: 4, finalOnly: false)
        }
        var names = [String]()
        for _ in 0..<100 {
            names = try FileManager.default.contentsOfDirectory(atPath: group.path)
            if names.contains(where: { $0.hasSuffix(".ask") }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let requests = names.filter { $0.hasSuffix(".ask") }
        let marker = try #require(requests.first)
        #expect(requests.count == 1 && marker.hasPrefix("0-"))
        #expect(try Data(contentsOf: group.appendingPathComponent(marker)) == Data([1]))
        try sealed.write(to: group.appendingPathComponent("0-caption.box"))
        let result = try await read.value
        #expect(result?.stage == .caption)
        try inbox.activate("user." + UUID().uuidString)
        do {
            _ = try await session.read(link, owner: owner, inbox: inbox, wait: 1, finalOnly: false)
            Issue.record("An earlier owner received a cached result")
        } catch RecipeImportError.changedAccount {}
    }


    @Test func rawEvidenceCannotChooseTheSourceOrSaveItself() throws {
        let link = try #require(SocialPostLink(short))
        func response(_ target: String, frames: [[String: Any]] = [], state: String = "ready") throws -> SocialFindings? {
            let data = try JSONSerialization.data(withJSONObject: [
                "canonical": target, "state": state, "caption": "Honey Tea:* 120 ml tea* 1 tsp honey* stir together",
                "frames": frames, "speech": "Enjoy.", "partial": false, "sampled": 2, "seconds": 6.8
            ])
            return try permit.decode(data, for: link)?.findings
        }
        let result = try #require(try response(canonical))
        let ticket = SocialTicket(owner: "guest", source: short, findings: result)
        #expect(ticket.creator == "@tester" && ticket.captionForConfirmation != nil)
        #expect(ticket.findings.recipes.first?.creator == "@tester")
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        #expect(throws: (any Error).self) { try response(canonical + "0") }
        #expect(throws: (any Error).self) { try response(canonical, frames: [["position": 300, "text": "oops"]]) }
        #expect(throws: (any Error).self) { try response(canonical, state: "writable") }
        #expect(throws: (any Error).self) { try permit.decode(Data(repeating: 32, count: 131_073), for: link) }
    }

    @Test func emptyCaptionWaitsForVideoAndNeverInventsAmounts() throws {
        let link = try #require(SocialPostLink(short))
        let noText: [String: Any] = ["canonical": canonical, "state": "caption", "caption": "Enjoy this!"]
        #expect(try permit.decode(JSONSerialization.data(withJSONObject: noText), for: link) == nil)
        let late = try JSONSerialization.data(withJSONObject: [
            "state": "ready", "canonical": canonical, "caption": "",
            "frames": [["position": 1, "text": "Cafe: Harbor Leaf, Portland"]],
            "speech": "", "partial": true, "sampled": 4, "seconds": 6.0
        ])
        let result = try #require(try permit.decode(late, for: link)?.findings)
        #expect(result.cafes.map(\.name) == ["Harbor Leaf"])
        #expect(result.incomplete && result.recipes.isEmpty)
    }

    @MainActor private final class Fixture {
        var rows = [RecipePart(name: "First"), RecipePart(name: "Second")]
    }

    @MainActor @Test func removingAConfirmedRowCannotCrashOrEditItsNeighbor() {
        let fixture = Fixture()
        let rows = Binding(get: { fixture.rows }, set: { fixture.rows = $0 })
        let first = rows.socialItem(fixture.rows[0])
        let second = rows.socialItem(fixture.rows[1])
        fixture.rows.removeFirst()
        #expect(first.wrappedValue.name == "First")
        first.name.wrappedValue = "Too late"
        #expect(fixture.rows.map(\.name) == ["Second"])
        second.name.wrappedValue = "Changed"
        #expect(fixture.rows.map(\.name) == ["Changed"])
        fixture.rows.removeAll()
        #expect(second.wrappedValue.name == "Second")
    }

    @Test func aCaptionCanArriveFirstButADeferredReadWaitsForTheMovie() throws {
        let link = try #require(SocialPostLink(short))
        let early: [String: Any] = ["state": "caption", "canonical": canonical,
                                    "caption": "Honey Tea:* 120 ml tea* 1 tsp honey* stir together"]
        let data = try JSONSerialization.data(withJSONObject: early)
        let initial = try #require(try permit.decode(data, for: link))
        #expect(initial.stage == .caption && initial.findings.recipes.count == 1)
        #expect(try permit.decode(data, for: link, finalOnly: true) == nil)
        var interrupted = early
        interrupted["partial"] = true
        let partial = try #require(try permit.decode(JSONSerialization.data(withJSONObject: interrupted),
                                                     for: link, finalOnly: true))
        #expect(partial.stage == .partial && partial.findings.incomplete)
        let base = SocialTicket(owner: "guest", source: short, findings: initial.findings)
        var copy = base
        copy.checkVideo(partial, against: base)
        #expect(copy.captionForConfirmation == nil)
        var edited = base
        edited.findings.recipes[0].drink.name = "Custom tea"
        edited.checkVideo(partial, against: base)
        #expect(edited.findings.recipes.map(\.drink.name) == ["Custom tea"])
    }

    @Test func aSignIsForReviewOnlyAndNeverChoosesABranch() throws {
        let link = try #require(SocialPostLink(short))
        let bytes = try JSONSerialization.data(withJSONObject: [
            "canonical": canonical, "state": "ready", "caption": "Cafe: Harbor Leaf, Portland",
            "frames": [["position": 4, "text": "Harbor Leaf\nCanal Street\nunrelated"]],
            "speech": "", "partial": false, "sampled": 2, "seconds": 9.0
        ])
        let checked = try #require(try permit.decode(bytes, for: link, finalOnly: true))
        #expect(checked.stage == .video)
        #expect(checked.signs["Harbor Leaf"] == "0:04 · Harbor Leaf / Canal Street")
        let cafe = try #require(checked.findings.cafes.first)
        #expect(cafe.chosen == nil && !cafe.query.contains("Canal"))
        #expect(!String(decoding: try JSONEncoder().encode(checked.findings), as: UTF8.self).contains("Canal"))
    }

    @Test func twoQueuedShortLinksResolvingToTheSamePostCannotCreateTwoSaves() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        func queue(_ source: String) throws -> SocialTicket {
            var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
            ticket.requestPreview()
            return try inbox.submitSocial(ticket)
        }
        func finish(_ request: SocialTicket) throws -> SocialTicket {
            var ticket = request
            let link = try #require(SocialPostLink(ticket.source))
            var findings = SocialReader.read(source: ticket.source, caption: "Tea\n1 cup tea\n1 tsp honey\nStir well.")
            findings.credit = SocialPreviewCredit(request: link, original: ticket.source, resolved: canonical)
            ticket.finishPost(findings)
            return try inbox.replaceSocial(ticket)
        }
        let a = try queue(short)
        let b = try queue("https://vm.tiktok.com/again")
        #expect(a.id != b.id)
        let first = try finish(a)
        let duplicate = try finish(b)
        #expect(duplicate == first)
        #expect(try inbox.socialReport(owner: "guest").tickets == [first])
    }

    @Test func readerHandoffIsOneUseAndBelongsToTheActiveDevelopmentLibrary() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = RecipeInbox(root: directory.appendingPathComponent("group"))
        let other = "user." + UUID().uuidString
        let id = UUID()
        let input = directory.appendingPathComponent("MugshotReader-\(id.uuidString).pair")
        let pair = settings([permit])
        try inbox.activate("guest")
        try JSONEncoder().encode(pair).write(to: input)
        #expect(throws: (any Error).self) {
            try inbox.acceptReader(id, owner: other, from: directory)
        }
        #expect(inbox.reader(owner: "guest") == nil)
        #expect(!FileManager.default.fileExists(atPath: input.path))
        try JSONEncoder().encode(pair).write(to: input)
        #expect(try inbox.acceptReader(id, owner: "guest", from: directory) == pair)
        #expect(!FileManager.default.fileExists(atPath: input.path))
        #expect(inbox.reader(owner: "guest") == pair)
        #expect(throws: (any Error).self) { try inbox.acceptReader(id, owner: "guest", from: directory) }
        try inbox.activate(other)
        #expect(inbox.reader(owner: other) == nil)
        #expect(inbox.reader(owner: "guest") == nil)
        try JSONEncoder().encode(settings([permit], expires: 0)).write(to: input)
        #expect(throws: (any Error).self) { try inbox.acceptReader(id, owner: other, from: directory) }
        #expect(!FileManager.default.fileExists(atPath: input.path))
    }

    @Test func accountExportOmitsThePairingWithoutInterruptingTheCheck() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        let owner = "user." + UUID().uuidString
        try inbox.activate(owner)
        var ticket = SocialTicket(owner: owner, source: short, findings: .init())
        ticket.requestPreview()
        let session = UUID()
        ticket.sharedReadSession = session
        let written = try inbox.submitSocial(ticket)
        let exported = try inbox.socialExport(owner: owner)
        let entry = try #require(exported.tickets.first)
        #expect(entry.sharedReadSession == nil && entry.source == short && entry.media == .preview)
        #expect(!String(decoding: try JSONEncoder().encode(entry), as: UTF8.self).contains(session.uuidString))
        #expect(try inbox.socialReport(owner: owner).tickets == [written])
    }

    @Test func sessionAndDuplicateReceiptsStayWithinTheOwner() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let file = try inbox.readerPath(owner: "guest")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(settings([permit])).write(to: file)
        #expect(inbox.reader(owner: "guest")?.posts == [permit])
        let next = "user." + UUID().uuidString
        try inbox.activate(next)
        #expect(inbox.reader(owner: "guest") == nil && inbox.reader(owner: next) == nil)
        try inbox.activate("guest", sharesEnabled: false)
        #expect(inbox.reader(owner: "guest") == nil)
        try inbox.activate("guest")

        func submit(_ input: String) throws -> SocialTicket {
            let link = try #require(SocialPostLink(input))
            var item = SocialReader.read(source: input, caption: "Tea\n1 cup tea\n1 tsp honey\nStir well.")
            item.credit = SocialPreviewCredit(request: link, original: input, resolved: canonical)
            var ticket = SocialTicket(owner: "guest", source: input, findings: item)
            ticket.confirm(.review)
            return try inbox.submitSocial(ticket)
        }
        let first = try submit(short)
        let repeatShare = try submit("https://vm.tiktok.com/reshared")
        #expect(first.id == repeatShare.id)
        #expect(try inbox.socialReport(owner: "guest").tickets.count == 1)
    }
}
#endif
