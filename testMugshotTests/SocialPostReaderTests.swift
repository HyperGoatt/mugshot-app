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

        let nonDrink = try read("This mixture is for external use only. Do not ingest it.")
        #expect(nonDrink.rejected.recipes && nonDrink.findings.isEmpty)
        var withdrawn = tapped
        withdrawn.finishConfirmedVideo(nonDrink)
        #expect(withdrawn.valid && withdrawn.action == .review)
        #expect(withdrawn.readyIDs(automatic: true).isEmpty && withdrawn.selectedIDs.isEmpty)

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

/// Only inline metadata belonging to a verified public post can contribute
/// evidence. Keep the fixtures independent of the names and URLs in live QA.
struct SocialPublicPostEvidenceTests {
    private typealias Fields = [String: Any]
    private let playback = "https://v8-web.tiktokcdn.com/clip.mp4"
    private let track = "https://v22.tiktokcdn.com/spoken.vtt"
    private let reelMovie = "https://scontent-node.cdninstagram.com/video.mp4"

    private func read(_ payload: Fields, host: String, attributes: String, request: SocialPostLink? = nil) throws -> SocialPublicPost {
        let body = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        let html = Data("<script \(attributes)>\(body)</script>".utf8)
        let page = try #require(SocialPostLink(host))
        return try SocialPublicPost.parse(html, for: page, requested: request ?? page)
    }

    private func clip(_ fields: Fields, attributes: String = #"type="application/json" id="__UNIVERSAL_DATA_FOR_REHYDRATION__""#) throws -> SocialPublicPost {
        var item: Fields = ["id": "234", "author": ["uniqueId": "test", "privateAccount": false],
                            "privateItem": false, "video": ["duration": 72, "playAddr": playback]]
        item.merge(fields) { _, new in new }
        let detail: Fields = ["statusCode": 0, "itemInfo": ["itemStruct": item]]
        return try read(["__DEFAULT_SCOPE__": ["webapp.video-detail": detail]],
                        host: "https://www.tiktok.com/@test/video/234", attributes: attributes)
    }

    private func reel(_ posts: [Fields], request: SocialPostLink? = nil) throws -> SocialPublicPost {
        let streams: [[Any]] = posts.map { media in
            let result: Fields = ["__bbox": ["result": ["data": ["xig_polaris_media": media]]]]
            return ["RelayPrefetchedStreamCache", [], "", ["key", result]]
        }
        let box: Fields = ["__bbox": ["require": streams]]
        return try read(["require": [["root", [], "", [box]]]],
                        host: "https://www.instagram.com/reel/TargetClip", attributes: #"type="application/json""#, request: request)
    }

    private var publicClip: Fields {
        ["code": "TargetClip", "media_type": 2, "product_type": "clips",
         "user": ["username": "bistro", "is_private": false],
         "video_versions": [NSNull(), ["url": reelMovie]], "caption": ["text": "From this post"]]
    }

    private func album(_ images: [Any], changing extra: Fields = [:]) throws -> SocialPublicPost {
        var item: Fields = ["id": "541", "author": ["uniqueId": "pages", "privateAccount": false],
                            "privateItem": false, "desc": "Drink collection",
                            "imagePost": ["title": "Kitchen notes", "images": images, "altText": "No index"]]
        item.merge(extra) { _, new in new }
        let detail: Fields = ["statusCode": 0, "itemInfo": ["itemStruct": item]]
        return try read(["__DEFAULT_SCOPE__": ["webapp.video-detail": detail]],
                        host: "https://www.tiktok.com/@pages/photo/541",
                        attributes: #"type="application/json" id="__UNIVERSAL_DATA_FOR_REHYDRATION__""#)
    }

    @Test func descriptionsStayWithTheSameSlideAcrossMissingOrRejectedImages() throws {
        let good = "https://p11-origin.tiktokcdn.com/slides/cover.jpg"
        let images: [Any] = [
            ["imageURL": ["urlList": [good]], "altText": "  Almond Tea\n2 tsp honey  "],
            NSNull(),
            ["imageURL": ["urlList": ["https://other.test/file"]], "alt_text": "Steep for 4 minutes."],
            ["imageURL": ["urlList": [good], "altText": "Nested link metadata"]],
            ["altText": "Serve cold.", "alt_text": "Serve cold."],
            ["altText": "4 g tea", "alt_text": "40 g tea"]
        ]
        let post = try album(images, changing: ["altText": "Unnumbered description",
                                             "suggested": [["altText": "Other post"]]])
        let gallery = try #require(post.album)
        #expect(gallery.pages.map { $0?.absoluteString } == [good, nil, nil, good, nil, nil])
        #expect(gallery.altTexts == ["Almond Tea\n2 tsp honey", nil, "Steep for 4 minutes.", nil, "Serve cold.", nil])
        #expect(gallery.altText(at: 2) == "Steep for 4 minutes.")
        #expect(gallery.altText(at: -1) == nil && gallery.altText(at: 6) == nil)
        #expect(post.movie == nil && post.accessibilityText == nil && !gallery.truncated)
        for changed: Fields in [["id": "999"], ["privateItem": true],
                                ["author": ["uniqueId": "other", "privateAccount": false]],
                                ["author": ["uniqueId": "pages", "privateAccount": true]]] {
            #expect(throws: RecipeImportError.self) { try album(images, changing: changed) }
        }
    }

    @Test func descriptionsRejectMetadataAndHonorPerSlideAndAggregateBudgets() throws {
        let unsafe: [Any] = ["https://other.test/private", "Site WWW.example.org/abc", "4 g\u{202e} vanilla",
                             "Kitchen notes", "Drink collection", "<script>x</script>", 1234,
                             String(repeating: "⚑", count: 683)]
        let rejected = try #require(try album(unsafe.map { ["altText": $0] }).album)
        #expect(rejected.altTexts.count == unsafe.count && rejected.altTexts.allSatisfy { $0 == nil })
        let big = String(repeating: "A", count: 2048)
        let valid = try #require(try album(Array(repeating: ["altText": big], count: 12)).album)
        #expect(valid.truncated && valid.altTexts.count == 10)
        #expect(valid.altText(at: 3) == big && valid.altText(at: 4) == nil && valid.altText(at: 10) == nil)
    }

    @Test func aBlankVideoDescriptionDoesNotHideThePostLevelDescription() throws {
        for empty: Any in ["", "  ", NSNull()] {
            let result = try clip(["video": ["duration": 5, "altText": empty],
                                   "altText": "List of three brewing steps"])
            #expect(result.accessibilityText == "List of three brewing steps")
        }
        let rejected = try clip(["video": ["duration": 5, "altText": "Unsafe\u{2067} text"]])
        #expect(rejected.accessibilityText == nil)
    }

    @Test func separatePublicDescriptionsRetainTheirBoundariesAndRejectDroppedFields() throws {
        let primary = "A glass of iced tea."
        let secondary = "For one serving, add 15 ml orange juice."
        let video: Fields = ["duration": 5, "altText": primary]
        let two = try clip(["video": video, "altText": secondary])
        #expect(two.accessibilityText == primary && two.additionalDescription == secondary && !two.missingDescription)
        let same = try clip(["video": video, "altText": primary])
        #expect(same.accessibilityText == primary && same.additionalDescription == nil && !same.missingDescription)
        let large = String(repeating: "a", count: 2049)
        let longField = try clip(["video": video, "altText": large])
        #expect(longField.missingDescription && longField.accessibilityText == primary && longField.additionalDescription == nil)
        let ambiguous = try album([["altText": primary, "alt_text": secondary]])
        #expect(ambiguous.missingDescription && ambiguous.album?.altText(at: 0) == nil)
        let overBudget = try album(Array(repeating: ["altText": String(large.dropLast())], count: 5))
        #expect(overBudget.missingDescription && overBudget.album?.altText(at: 4) == nil)
        let blank = try album([["altText": " "], ["altText": NSNull()], ["altText": "Drink collection"]])
        #expect(!blank.missingDescription)
    }

    @Test func rootedShortLinkRedirectsStayOnTheOriginalHostAndEndAtAPost() throws {
        let service = "https://www.instagram.com"
        let share = try #require(SocialPostLink(service + "/share/reel/AbC"))
        let target = try SocialPublicPost.destination("/Maker/reel/TargetClip/?igsh=tracking", for: share)
        #expect(target.identity == service + "/reel/TargetClip")
        let short = try #require(SocialPostLink("https://www.tiktok.com/t/Small"))
        let photo = try SocialPublicPost.destination("/@pages/photo/541?ref=drop", for: short)
        #expect(photo.url.absoluteString == "https://www.tiktok.com/@pages/photo/541")
        for invalid in ["//www.instagram.com/reel/Other", "//other.test/reel/Other", "relative/reel/Bad",
                        "/../reel/Other", "/p/Still", "/share/reel/Second", "/@pages/video/541"] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(invalid, for: share) }
        }
        #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination("/reel/Other", for: target) }
    }

    @Test func captureTheCompleteCaptionOnceWithoutCombiningIncompatibleText() throws {
        let full = "Rose tea\n2 tsp syrup\n200 ml tea\nStir. #rosedrinks"
        let duplicate = [["desc": full], ["desc": full]]
        #expect(try clip(["contents": duplicate]).caption == full)
        #expect(try clip(["desc": "Rose tea…", "contents": duplicate]).caption == full)
        #expect(try clip(["desc": full, "contents": duplicate]).caption == full)
        #expect(try clip(["desc": "4 tsp syrup", "contents": duplicate]).caption == "4 tsp syrup")
        #expect(try clip(["contents": [["desc": full], ["desc": "4 tsp syrup"]]]).caption.isEmpty)
        #expect(try clip(["comments": duplicate, "suggested": duplicate, "desc": ""]).caption.isEmpty)
        #expect(throws: RecipeImportError.self) { try clip(["privateItem": true, "contents": duplicate]) }
    }

    @Test func onlyMatchingUngatedReelMetadataCanSupplyAPlaybackAndCaption() throws {
        let neighbor: Fields = ["code": "Other", "if_not_gated_logged_out": ["caption": ["text": "Not this post"]]]
        let target: Fields = ["code": "TargetClip", "if_not_gated_logged_out": publicClip]
        let found = try reel([neighbor, target])
        #expect(found.movie?.absoluteString == reelMovie)
        #expect(found.caption == "From this post")
        var blocked = target
        blocked["gating_ruling"] = ["message": "Unavailable"]
        #expect(throws: RecipeImportError.self) { try reel([neighbor, blocked, target]) }
        #expect(throws: RecipeImportError.self) { try reel([neighbor]) }
    }

    @Test func publicMoviesCanBeLongerThanAttachmentsWithinTheSameByteBudget() throws {
        let original: Fields = ["Format": "WEBVTT", "LanguageCodeName": "spa-MX", "Url": track, "Size": 880]
        let medium: Fields = ["CodecType": "h265", "PlayAddr": ["Width": 720, "Height": 1280,
                             "UrlList": [NSNull(), playback], "DataSize": 14_000_000]]
        let large: Fields = ["CodecType": "h264", "PlayAddr": ["Width": 1080, "Height": 1920,
                            "UrlList": [playback + "?hd"], "DataSize": 44_000_000]]
        var video: Fields = ["duration": 423, "bitrateInfo": [NSNull(), large, medium],
                             "subtitleInfos": [NSNull(), original]]
        let movie = try clip(["video": video])
        #expect(movie.movie?.absoluteString == playback)
        #expect(movie.subtitles?.absoluteString == track)
        #expect(movie.duration == 423 && movie.languageHint == "es-MX")
        #expect(movie.movieAlternate?.absoluteString == playback + "?hd")
        for invalid in [0, -1, 601, true, "423"] as [Any] {
            video["duration"] = invalid
            let invalidMovie = try clip(["video": video])
            #expect(invalidMovie.movie == nil && invalidMovie.subtitles == nil)
        }
    }

    @Test func ordinaryWebVTTFormattingKeepsOnlyTheSpokenText() {
        let document = """
        WEBVTT
        Kind: captions
        Language: fr

        NOTE editor text
        Ignore this block.

        segment-1
        00:02.000 --> 00:04.000 align:start position:20%
        <b>1 cuillère</b> de miel.

        03:24.200 --> 03:27.750 line:90%
        Mélanger <c.blue>avec</c> le thé.
        """
        let result = "1 cuillère de miel. Mélanger avec le thé."
        #expect(SocialPostHTTP.cueText(Data(document.utf8)) == result)
        #expect(SocialPostHTTP.cueText(Data(document.replacingOccurrences(of: "\n", with: "\r").utf8)) == result)
        for bad in ["<img src=x>", "<script>alert(1)</script>", "https://bad.test", "a\u{0000}b"] {
            let poisoned = document.replacingOccurrences(of: "de miel.", with: bad)
            #expect(SocialPostHTTP.cueText(Data(poisoned.utf8)) == nil)
        }
    }

    @Test func inlineWordClocksKeepTheWholeCueAndLaterPrivacyNotice() {
        let document = """
        WEBVTT

        00:00:01.300 --> 00:00:04.000
        <v Guide><lang en>Add<00:01.500><c> 1.5</c> <00:00:02.100><b>tsp</b>
        of <00:03.400>cocoa.</lang></v>

        00:04.500 --> 00:06.000
        Please keep these locations private.
        """
        let cues = SocialPostHTTP.cues(Data(document.utf8), duration: 6)
        #expect(cues.map(\.position) == [1, 4])
        #expect(cues.map(\.text) == ["Add 1.5 tsp of cocoa.", "Please keep these locations private."])
        #expect(SocialReader.rejections("Two coffee shops", cues).cafes)
    }

    @Test func wordClocksCannotChangeAmountsOrTurnOtherTagsIntoEvidence() throws {
        let start = "WEBVTT\n\n00:01.000 --> 00:03.000\n"
        for line in ["Milk <00:01.000>and coffee", "Milk <00:03.000>and coffee",
                     "Milk <00:00.999>and coffee", "Milk <00:03.001>and coffee",
                     "Milk <00:01.500>and <00:01.500>coffee", "Milk <00:02.100>and <00:02.000>coffee",
                     "Milk <00:01.500> <00:02.000>coffee", "Milk <00:01.50>and coffee",
                     "Milk <00:01.500 style>and coffee", "Milk <00:<b>01.500</b>>and coffee",
                     "Milk <00:01.500><i>and</i> <img>coffee", "Co<00:01.500>ffee",
                     "1<00:01.500><c>0</c> ml", "1 <00:01.500>0 ml", "1.<00:01.500> 5 tsp",
                     "1<00:01.500> / 2 tsp", "1 . <00:01.500>5 tsp", "Time <00:01.500>.",
                     "1 <00:01.500>/2 tsp", "Milk <00:01.500>https://example.test",
                     "Milk <00:01.500>\u{202e}coffee"] {
            #expect(SocialPostHTTP.cues(Data((start + line).utf8)).isEmpty, "\(line)")
        }
        let json = try JSONSerialization.data(withJSONObject: ["utterances": [
            ["start_time": 1000, "end_time": 3000, "text": "Milk <00:01.500>and coffee"]
        ]])
        #expect(SocialPostHTTP.cues(json).isEmpty)
    }

    @Test func inlineClocksCountTowardBothTextBudgets() {
        let header = "00:01.000 --> 00:03.000\n"
        let timing = " <00:02.000>tea"
        let row = header + String(repeating: "a", count: 640 - timing.utf8.count) + timing
        func track(_ rows: [String]) -> Data { Data(("WEBVTT\n\n" + rows.joined(separator: "\n\n")).utf8) }
        #expect(SocialPostHTTP.cues(track([row])).count == 1)
        #expect(SocialPostHTTP.cues(track([row + "s"])).isEmpty)
        #expect(SocialPostHTTP.cues(track(Array(repeating: row, count: 39))).isEmpty)
    }

    @Test func wrappedCreatorCuesKeepTheirTimestampsAndTextLimits() throws {
        func read(_ middle: String) throws -> [SocialEvidence] {
            let utterances: [Fields] = [
                ["start_time": 300, "end_time": 1300, "text": "To finish,"],
                ["start_time": 2600, "end_time": 4000, "text": middle],
                ["start_time": 4200, "end_time": 6200, "text": "Serve cold."]
            ]
            let data = try JSONSerialization.data(withJSONObject: ["utterances": utterances])
            return SocialPostHTTP.cues(data, duration: 7)
        }
        for separator in ["\r\n", "\n", "\r", "\t"] {
            let cues = try read("add 1.5 tsp" + separator + "of vanilla.")
            #expect(cues.map(\.position) == [0, 2, 4])
            #expect(cues.map(\.text) == ["To finish,", "add 1.5 tsp of vanilla.", "Serve cold."])
        }
        for invalid in ["one\u{0b}shot", "\t\n", "read https:\n//example.test", "left\u{202e}right",
                        "A" + String(repeating: "\t", count: 640) + "B"] {
            #expect(try read(invalid).isEmpty)
        }
    }

    @Test func creatorCaptionsPreferTheOriginalAndDoNotReadWordMetadata() throws {
        let native: Fields = ["Format": "creator_caption", "LanguageCodeName": "por-BR",
                              "Source": "LC", "Url": track, "Size": 24_891]
        let translation: Fields = ["Format": "webvtt", "LanguageCodeName": "eng-US",
                                   "Source": "MT", "Url": track + "?en", "Size": 19_800]
        let video: Fields = ["playAddr": playback, "duration": 181, "subtitleInfos": [translation, native]]
        let post = try clip(["textLanguage": "pt", "video": video])
        #expect(post.subtitles?.absoluteString == track)
        #expect(post.languageHint == "pt-BR" && post.subtitleAlternate == nil)
        let translated: Fields = ["playAddr": playback, "duration": 181, "subtitleInfos": [translation]]
        let noOriginal = try clip(["textLanguage": "pt", "video": translated])
        #expect(noOriginal.subtitles?.absoluteString == track + "?en" && noOriginal.languageHint == "pt")
        #expect(try clip(["video": translated]).languageHint == nil)
        let data = try JSONSerialization.data(withJSONObject: ["utterances": [
            ["text": "Duas colheres", "start_time": 40, "end_time": 2100, "words": [["text": "no"]]],
            ["text": "de mel.", "start_time": 2100, "end_time": 4320, "words": NSNull()]
        ]])
        #expect(SocialPostHTTP.cueText(data) == "Duas colheres de mel.")
        let cues = SocialPostHTTP.cues(data, duration: 20)
        #expect(cues.map(\.position) == [0, 2] && cues.allSatisfy { $0.kind == .speech })
        #expect(SocialPostHTTP.cues(data, duration: 2).isEmpty)
        for time in [true, -1, 700_000, "1200", 0.25] as [Any] {
            let invalid: Fields = ["text": "Ignored", "start_time": 0, "end_time": time]
            #expect(try SocialPostHTTP.cueText(JSONSerialization.data(withJSONObject: ["utterances": [invalid]])) == nil)
        }
    }

    @Test func dataScriptsRequireTheirActualTypeAndIdentityAttributes() throws {
        let id = "__UNIVERSAL_DATA_FOR_REHYDRATION__"
        let valid = "nonce='somevalue' id='\(id)' type='application/json'"
        #expect(try clip(["desc": "Cafe visit"], attributes: valid).caption == "Cafe visit")
        for attrs in ["data-id=\"\(id)\" type=\"application/json\"", "id=\"\(id)\" data-type=\"application/json\"",
                      "id=\"\(id)\" type=\"application/json\" src=\"elsewhere\""] {
            #expect(throws: RecipeImportError.self) { try clip([:], attributes: attrs) }
        }
    }

    @Test func coverAndAltTextBelongToTheClipOnlyAndNeverCountAsVideo() throws {
        let photo = "https://p3-origin.tiktokcdn.com/post.jpg"
        let image = "https://scontent-node.cdninstagram.com/title.jpg"
        let clip = try clip(["video": ["duration": 602, "originCover": image, "cover": photo,
                                       "altText": "Handwritten drink card"], "desc": "Spring drinks"])
        #expect(clip.cover?.absoluteString == photo && clip.accessibilityText == "Handwritten drink card")
        #expect(clip.caption == "Spring drinks" && clip.movie == nil)
        var post = publicClip
        post["video_duration"] = 700
        post["image_versions2"] = ["candidates": [["url": photo], ["url": image]]]
        post["accessibility_caption"] = "Cafe sign on an awning"
        post["video_subtitles_uri"] = track
        let reelCover = try reel([["code": "TargetClip", "if_not_gated_logged_out": post]])
        #expect(reelCover.cover?.absoluteString == image && reelCover.accessibilityText == "Cafe sign on an awning")
        #expect(reelCover.movie == nil && reelCover.subtitles == nil)
        post["accessibility_caption"] = "Follow https://unknown.test"
        post["image_versions2"] = ["candidates": [["url": "https://scontent.cdninstagram.com.example.test/im"]]]
        post["user"] = ["username": "bistro", "is_private": false, "accessibility_caption": "Other", "cover": image]
        let irrelevant = try reel([["code": "TargetClip", "if_not_gated_logged_out": post]])
        #expect(irrelevant.cover == nil && irrelevant.accessibilityText == nil)
    }

    @Test func onlyAnEmptyTransientMediaTransferCanUseAnAlternateURL() throws {
        let variant: Fields = ["CodecType": "h264", "PlayAddr": ["DataSize": 3_400_000,
                              "UrlList": [playback, playback, reelMovie, "https://v12.tiktokcdn.com/clip.mp4"]]]
        let result = try clip(["video": ["duration": 140, "bitrateInfo": [variant]]])
        #expect(result.movie?.absoluteString == playback && result.movieAlternate?.host == "v12.tiktokcdn.com")
        for part in [SocialPostHTTP.Part.movie, .subtitles] {
            #expect(part.canRetry(bytes: 0, status: 503))
            #expect(part.canRetry(bytes: 0, error: .cannotFindHost))
            #expect(!part.canRetry(bytes: 1, error: .networkConnectionLost))
            #expect(!part.canRetry(bytes: 0, error: .cancelled))
            for code in [200, 302, 401, 403, 404, 429] { #expect(!part.canRetry(bytes: 0, status: code)) }
        }
        #expect(!SocialPostHTTP.Part.page.canRetry(bytes: 0, status: 503))
    }

    @Test func captionVoicesAndLanguagesPreserveSpeechWithoutSupplyingAnExtraName() {
        let document = """
        WEBVTT

        00:00.400 --> 00:02.000
        <v.host Paper Gate Coffee><lang es-MX>Servir
        con hielo.</lang></v>

        00:03.500 --> 00:05.100
        <v Anne-Marie O’Neil>Whisk <b>20 ml</b> of tea.

        00:06.000 --> 00:07.000
        <lang zh-Hant>紅茶</lang>
        """
        let evidence = SocialPostHTTP.cues(Data(document.utf8))
        #expect(evidence.map(\.position) == [0, 3, 6])
        #expect(evidence.map(\.text) == ["Servir con hielo.", "Whisk 20 ml of tea.", "紅茶"])
        for bad in ["<v X>10</v><v Y>0 ml", "<v >Tea", "<lang en-US>tea", "<v A></v>",
                    "<v A>http://example.com", "<v A><img src=x></v>", "<v \u{202e}A>Tea",
                    "<v " + String(repeating: "x", count: 180) + ">tea"] {
            let track = document.replacingOccurrences(of: "<lang zh-Hant>紅茶</lang>", with: bad)
            #expect(SocialPostHTTP.cues(Data(track.utf8)).isEmpty)
        }
    }

    @Test func denseTimedTracksStayBoundedAndChronological() throws {
        func track(_ count: Int) throws -> Data {
            let lines: [Fields] = (0..<count).map {
                ["text": String(repeating: "tea ", count: 100), "start_time": $0 * 1000, "end_time": $0 * 1000 + 800]
            }
            return try JSONSerialization.data(withJSONObject: ["utterances": lines])
        }
        #expect(try SocialPostHTTP.cues(track(48)).count == 48)
        #expect(try SocialPostHTTP.cues(track(63)).isEmpty)
        let start = "WEBVTT\n\n02:21.200 --> 02:24.000\nStir.\n\n"
        #expect(SocialPostHTTP.cues(Data(start.utf8)).map(\.position) == [141])
        for other in ["02:15.000 --> 02:19.000", "10:10.000 --> 10:11.000",
                      "02:23.000 --> 02:22.000", "02:22.000 --> 02:23.000 onclick:a"] {
            #expect(SocialPostHTTP.cues(Data((start + other + "\nOops.").utf8)).isEmpty)
        }
    }

    @Test func anEligiblePublicTrackCanRemainAvailableWithoutAMovie() throws {
        let cue: Fields = ["Format": "webvtt", "LanguageCodeName": "deu-DE", "Url": track, "Size": 1400]
        let blocked: Fields = ["CodecType": "h264", "PlayAddr": ["DataSize": SocialFiles.movieLimit + 1, "UrlList": [playback]]]
        let video: Fields = ["duration": 150, "subtitleInfos": [cue], "bitrateInfo": [blocked]]
        let post = try clip(["video": video])
        #expect(post.movie == nil && post.movieAlternate == nil)
        #expect(post.subtitles?.absoluteString == track && post.languageHint == "de-DE")
        #expect(throws: RecipeImportError.self) { try clip(["secret": true, "video": video]) }
        var fields = publicClip
        fields["video_versions"] = []
        fields["video_subtitles_uri"] = reelMovie + "?track"
        let media: Fields = ["code": "TargetClip", "if_not_gated_logged_out": fields]
        let parsed = try reel([media])
        #expect(parsed.movie == nil && parsed.subtitles?.absoluteString == reelMovie + "?track")
        #expect(throws: RecipeImportError.self) { try reel([media.merging(["gating_ruling": true]) { first, _ in first }]) }
    }

    @Test func aSharedPostRedirectCanOnlyOpenAVerifiedReel() throws {
        let root = "https://www.instagram.com"
        let share = try #require(SocialPostLink(root + "/share/p/ShortCode"))
        let origin = try SocialPublicPost.destination(root + "/reels/TargetClip/?tracking=discard", for: share)
        #expect(origin.identity == root + "/reel/TargetClip")
        let parsed = try reel([["code": "TargetClip", "if_not_gated_logged_out": publicClip]], request: share)
        #expect(parsed.credit.valid(for: share.url.absoluteString) && parsed.credit.canonical == origin.identity)
        for path in ["/p/TargetClip", "/share/reel/TargetClip", "/share/p/Another", "/tv/TargetClip"] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(root + path, for: share) }
        }
        for change: Fields in [["media_type": 8], ["product_type": "feed"], ["is_private": true],
                               ["user": ["username": "bistro", "is_private": true]], ["code": "Other"]] {
            let post = publicClip.merging(change) { _, replacement in replacement }
            let item: Fields = ["code": "TargetClip", "if_not_gated_logged_out": post]
            #expect(throws: RecipeImportError.self) { try reel([item], request: share) }
        }
    }

    @Test func aMediaRetryChecksThatSharingIsStillAuthorized() async throws {
        final class Access: @unchecked Sendable {
            private let lock = NSLock()
            private var first = true
            func check() throws {
                try lock.withLock {
                    guard first else { throw RecipeImportError.changedAccount }
                    first = false
                }
            }
        }
        let access = Access()
        let http = SocialPostHTTP(testProtocol: SimulatedPostCDN.self) { try access.check() }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let urls = ["unavailable", "timeout"].map { "https://v8-web.tiktokcdn.com/" + $0 }
        let variant: Fields = ["CodecType": "h264", "PlayAddr": ["DataSize": 20, "UrlList": urls]]
        let post = try clip(["video": ["duration": 90, "bitrateInfo": [variant]]])
        do {
            try await http.download(post, to: file)
            Issue.record("Ownership must be verified again before sending another request.")
        } catch RecipeImportError.changedAccount {}
        #expect(try Data(contentsOf: file).isEmpty)
    }

    @Test func anExhaustedTransferKeepsTheNetworkErrorForSaveWhenReady() async throws {
        let http = SocialPostHTTP(testProtocol: SimulatedPostCDN.self)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        for (routes, expected) in [
            (["timeout"], URLError.Code.timedOut),
            (["dns", "timeout"], .timedOut),
            (["unavailable", "timeout"], .timedOut),
            (["timeout", "unavailable"], .timedOut),
            (["broken", "timeout"], .networkConnectionLost),
            (["untrusted", "timeout"], .serverCertificateUntrusted)
        ] {
            let urls = routes.map { "https://v8-web.tiktokcdn.com/" + $0 }
            let variant: Fields = ["CodecType": "h264", "PlayAddr": ["DataSize": 20, "UrlList": urls]]
            let post = try clip(["video": ["duration": 90, "bitrateInfo": [variant]]])
            do {
                try await http.download(post, to: file)
                Issue.record("An interrupted download cannot complete.")
            } catch {
                #expect((error as? URLError)?.code == expected)
            }
        }
        for pair in [["slow", "timeout"], ["timeout", "slow"]] {
            let urls = pair.map { "https://v8-web.tiktokcdn.com/" + $0 }
            let variant: Fields = ["CodecType": "h264", "PlayAddr": ["DataSize": 20, "UrlList": urls]]
            let postponed = try clip(["video": ["duration": 90, "bitrateInfo": [variant]]])
            await #expect(throws: RecipeImportError.self) { try await http.download(postponed, to: file) }
        }
    }
}

/// Exercise URLSession's real response and completion delegates without
/// contacting a platform or using a signed media URL.
private final class SimulatedPostCDN: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, request.value(forHTTPHeaderField: "Accept") == "video/mp4",
              request.value(forHTTPHeaderField: "Referer") == "https://www.tiktok.com/@test/video/234" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let code: URLError.Code
        switch url.lastPathComponent {
        case "dns": code = .cannotFindHost
        case "timeout": code = .timedOut
        case "untrusted": code = .serverCertificateUntrusted
        default:
            let broken = url.lastPathComponent == "broken"
            var headers = ["Content-Type": "video/mp4"]
            if url.lastPathComponent == "slow" { headers["Retry-After"] = "15" }
            guard let response = HTTPURLResponse(url: url, statusCode: broken ? 200 : 503, httpVersion: nil,
                                                headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !broken {
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            client?.urlProtocol(self, didLoad: Data([0, 0, 0, 20]))
            code = .networkConnectionLost
        }
        client?.urlProtocol(self, didFailWithError: URLError(code))
    }
}

struct SocialPostBindingTests {
    private actor SubtitleRequests {
        private(set) var credits = [SocialPreviewCredit]()
        func record(_ credit: SocialPreviewCredit) { credits.append(credit) }
    }

    @Test func aSavedShortLinkCannotRequestAnotherPostsPage() async throws {
        let http = SocialPostHTTP(testProtocol: BoundShareRedirect.self)
        let link = try #require(SocialPostLink("https://www.tiktok.com/t/ReturnLater"))
        let first = try #require(SocialPreviewCredit(request: link, original: link.identity,
                                                     resolved: "https://www.tiktok.com/@other/photo/278"))
        do {
            _ = try await http.post(link, matching: first)
            Issue.record("The short link no longer resolves to the original post.")
        } catch RecipeImportError.unreadable {}
        let stable = try #require(SocialPostLink("https://www.tiktok.com/t/Unchanged"))
        let current = try #require(SocialPreviewCredit(request: stable, original: stable.identity,
                                                       resolved: "https://www.tiktok.com/@maker/video/544"))
        let accepted = try await http.post(stable, matching: current)
        #expect(accepted.credit == current && accepted.caption == "The same post")
    }

    @Test func anotherCreatorCannotTriggerLookupsOrMediaEvenFromCache() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let service = "https://www.instagram.com"
        let short = try #require(SocialPostLink(service + "/share/reel/Local"))
        let page = try #require(SocialPostLink(service + "/reel/Shared"))
        let first = try #require(SocialPreviewCredit(request: short, original: short.identity,
                                                     resolved: service + "/previous/reel/Shared"))
        let later = try #require(SocialPreviewCredit(request: short, original: short.identity,
                                                     resolved: service + "/replacement/reel/Shared"))
        #expect(first.canonical == later.canonical && first.handle != later.handle)
        for cached in [false, true] {
            let tracks = SubtitleRequests()
            let post = SocialPublicPost(page: page, credit: later, caption: cached ? "📍Garden Cafe, Tucson" : "",
                                        movie: page.url, subtitles: page.url, cover: page.url,
                                        venueToCheck: cached ? nil : SocialCafe(name: "Gallery", city: "Tucson"))
            let reader = SocialDeviceReader(load: { _ in post },
                subtitles: { await tracks.record($0.credit); return [] },
                cover: { _ in Issue.record("Requested a mismatched cover."); return nil },
                searchVenue: { _ in Issue.record("Queried Maps for a different creator."); return [] },
                inspect: { _ in Issue.record("Read a different creator’s movie."); return .init(framesDecoded: 1) })
            if cached {
                // This first read has no prior identity. Check its own
                // subtitles for withheld places before presenting the cafe.
                let initial = try await reader.read(short, owner: "guest", inbox: inbox, finalOnly: false)
                #expect(initial.stage == .caption)
                #expect(initial.findings.credit == later)
            }
            let beforeMismatch = await tracks.credits
            #expect(beforeMismatch == (cached ? [later] : []))
            do {
                _ = try await reader.read(short, owner: "guest", inbox: inbox, finalOnly: true, matching: first)
                Issue.record("Cross-creator read unexpectedly succeeded.")
            } catch RecipeImportError.unreadable {}
            let afterMismatch = await tracks.credits
            #expect(afterMismatch == beforeMismatch)
        }
    }
}

/// A disallowed GET fails with a transport error, distinct from the reader's
/// own identity rejection. No live request can escape this test protocol.
private final class BoundShareRedirect: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url else { return }
        let path = "/@maker/video/544"
        let redirect = request.httpMethod == "HEAD"
        let destination = url.lastPathComponent == "ReturnLater" ? "/@maker/video/401" : path
        let headers = redirect ? ["Location": destination + "?ref=drop"] : ["Content-Type": "text/html"]
        guard redirect || (url.path == path && url.query == nil),
              let response = HTTPURLResponse(url: url, statusCode: redirect ? 302 : 200, httpVersion: nil,
                                             headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !redirect {
            let body = """
            <script type="application/json" id="__UNIVERSAL_DATA_FOR_REHYDRATION__">
            {"__DEFAULT_SCOPE__":{"webapp.video-detail":{"statusCode":0,"itemInfo":{"itemStruct":{
            "author":{"uniqueId":"maker","privateAccount":false},"id":"544","privateItem":false,
            "desc":"The same post","video":{}}}}}}
            </script>
            """
            client?.urlProtocol(self, didLoad: Data(body.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension SocialPostBindingTests {
    @Test func changingOwnersOrPausingDuringExpansionStopsBeforeTheDetailRequest() async throws {
        for mode in ["switch", "pause"] {
            let key = mode + UUID().uuidString
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(key)
            defer { try? FileManager.default.removeItem(at: root) }
            let inbox = RecipeInbox(root: root)
            try inbox.activate("guest")
            let short = try #require(SocialPostLink("https://www.tiktok.com/t/" + key))
            let host = SocialHostEvidence(caption: "📍 Garden Cafe, Tucson", evidence: [], incomplete: false)
            let reader = SocialDeviceReader(host: host, http: SocialPostHTTP(testProtocol: OwnerChangeRedirect.self))
            do {
                _ = try await reader.read(short, owner: "guest", inbox: inbox, finalOnly: true)
                Issue.record("A previous owner's host clues cannot rescue the request.")
            } catch RecipeImportError.changedAccount where mode == "switch" {
                #expect(try inbox.activeOwner() != "guest")
            } catch RecipeImportError.unavailable where mode == "pause" {
                #expect(inbox.sharesPaused)
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("requested").path))
        }
    }

    @Test func aFailedOwnerCheckNeverBecomesHostEvidenceAfterReactivation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root)
        try inbox.activate("guest")
        let link = try #require(SocialPostLink("https://www.tiktok.com/t/OnlyOne"))
        let host = SocialHostEvidence(caption: "📍 Garden Cafe, Tucson", evidence: [], incomplete: false)
        let reader = SocialDeviceReader(load: { _ in
            // The guest is active again by the time the caller catches the error.
            throw RecipeImportError.changedAccount
        }, host: host, inspect: { _ in Issue.record("Read a movie across accounts."); return .init() })
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            Issue.record("An owner check failure was lost.")
        } catch RecipeImportError.changedAccount {}
    }
}

/// Modify only the ephemeral test inbox before delivering the HEAD response.
/// A GET records its attempt even if a later account check rejects the read.
private final class OwnerChangeRedirect: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        do {
            guard let url = request.url, url.pathComponents.count >= 3 else { throw URLError(.badURL) }
            let redirect = request.httpMethod == "HEAD"
            let key = redirect ? url.lastPathComponent : String(url.pathComponents[1].dropFirst())
            guard UUID(uuidString: String(key.suffix(36))) != nil else { throw URLError(.badURL) }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(key)
            guard redirect else {
                try Data().write(to: root.appendingPathComponent("requested"))
                throw URLError(.badURL)
            }
            let inbox = RecipeInbox(root: root)
            if key.hasPrefix("switch") { try inbox.activate("user." + UUID().uuidString) }
            else { try inbox.activate("guest", sharesEnabled: false) }
            let headers = ["Location": "/@" + key + "/video/289"]
            guard let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: headers)
            else { throw URLError(.badServerResponse) }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}
#endif
