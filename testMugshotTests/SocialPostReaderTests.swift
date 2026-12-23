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
