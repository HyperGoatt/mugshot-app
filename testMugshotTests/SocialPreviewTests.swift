#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialPreviewTests {
    let short = "https://www.tiktok.com/t/qwerty/"
    let long = "https://www.tiktok.com/@fixture/video/123"
    let reel = "https://www.instagram.com/reel/abcd"

    @Test func aGuestOrLinkPreviewCannotGrantPermissionToSendContent() {
        var guest = SocialTicket(owner: "guest", source: short, findings: .init())
        guest.media = .movie
        guest.confirm(.whenReady)
        guest.requestAnalysis = true
        #expect(!guest.valid)
        var post = SocialTicket(owner: "user." + UUID().uuidString.lowercased(), source: long, findings: .init())
        post.requestPreview()
        post.requestAnalysis = true
        #expect(!post.valid)
    }

    @Test func aPreviewCanIdentifyABookmarkWithoutInventingAResult() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let request = try #require(SocialPostLink(short))
        let canonical = try #require(SocialPostLink(long))
        var item = SocialTicket(owner: "guest", source: short, findings: .init())
        item.requestPreview()
        var saved = try inbox.submitSocial(item)
        var reply = SocialFindings()
        reply.credit = SocialPreviewCredit(request: request, original: short, resolved: long + "?tracking=private")
        saved.finishPreview(reply)
        let record = try inbox.replaceSocial(saved)
        #expect(record.creator == "@fixture")
        #expect(record.previewStatus == .noDetails && record.action == .linkOnly)
        #expect(!record.isFinished && record.selectedIDs.isEmpty)
        #expect(try inbox.sharedPost(owner: "guest", link: canonical) == record)
        #expect(try inbox.sharedPost(owner: "guest", link: request) == record)
        let other = try #require(SocialPostLink(long + "4"))
        #expect(try inbox.sharedPost(owner: "guest", link: other) == nil)
        let data = try JSONEncoder().encode(record)
        #expect(!String(decoding: data, as: UTF8.self).contains("tracking"))
        var again = SocialTicket(owner: "guest", source: long, findings: .init())
        again.confirm(.linkOnly)
        #expect(try inbox.submitSocial(again) == record)
        #expect(try inbox.socialReport(owner: "guest").tickets.count == 1)

        // Simulate termination after writing the full post but before
        // removing the corresponding short-link bookmark.
        let cafe = SocialCafe(name: "Meadow", city: "Austin")
        var rich = SocialTicket(owner: "guest", source: long, findings: .init(cafes: [cafe]))
        rich.confirm(.review)
        let written = try inbox.socialDirectory(owner: "guest") { directory in
            try SocialFiles.create(rich, directory: directory, movie: nil)
        }
        #expect(try inbox.socialReport(owner: "guest").tickets == [written])
        #expect(try inbox.socialReport(owner: "guest").tickets == [written])
    }

    @Test func aRicherShareKeepsTheVerifiedAuthorAndBothWaysBackToThePost() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let request = try #require(SocialPostLink(short))
        let canonical = try #require(SocialPostLink(long))
        var bookmark = SocialTicket(owner: "guest", source: short, findings: .init())
        bookmark.requestPreview()
        var reply = SocialFindings()
        reply.credit = SocialPreviewCredit(request: request, original: short, resolved: long)
        bookmark.finishPreview(reply)
        _ = try inbox.submitSocial(bookmark)
        let recipe = "Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice."
        let reading = SocialReader.read(source: long, caption: recipe)
        var upgrade = SocialTicket(owner: "guest", source: long, findings: reading)
        upgrade.confirm(.review)
        let result = try inbox.submitSocial(upgrade)
        #expect(result.action == .review && result.valid)
        #expect(result.creator == "@fixture")
        #expect(result.findings.recipes.first?.creator == "@fixture")
        #expect(try inbox.sharedPost(owner: "guest", link: canonical) == result)
        #expect(try inbox.sharedPost(owner: "guest", link: request) == result)
        #expect(try inbox.socialReport(owner: "guest").tickets.count == 1)
    }

    @Test func onlyTheExactRedirectCanSupplyAnInstagramByline() throws {
        let url = try #require(SocialPostLink(reel))
        let resolved = "https://www.instagram.com/one.bar/reel/abcd/?ignored=true"
        let credit = try #require(SocialPreviewCredit(request: url, original: reel, resolved: resolved))
        #expect(credit.handle == "@one.bar")
        #expect(credit.canonical == reel)
        #expect(SocialPreviewCredit(request: url, original: reel, resolved: resolved.replacingOccurrences(of: "abcd", with: "aBcd")) == nil)
        #expect(SocialPreviewCredit(request: url, original: short, resolved: resolved) == nil)
        #expect(SocialPreviewCredit(request: url, original: reel, resolved: long) == nil)
    }

    @Test func pluralReelsAndCreatorRoutesReferToTheSameCaseSensitiveReelOnly() throws {
        let shared = "https://www.instagram.com/reels/abcd/"
        let link = try #require(SocialPostLink(shared))
        let creator = "https://www.instagram.com/one.bar/reel/abcd/"
        let credit = try #require(SocialPreviewCredit(request: link, original: shared, resolved: creator))
        #expect(credit.valid(for: shared))
        #expect(credit.handle == "@one.bar")
        let saved = SocialTicket(owner: "guest", source: shared, findings: .init())
        #expect(saved.source.hasSuffix("/reels/abcd"))
        #expect(saved.matchesPost(reel))
        for different in ["one.bar/p/abcd", "one.bar/reel/abcD", "accounts/reel/abcd", "tv/abcd"] {
            let url = "https://www.instagram.com/" + different
            #expect(!link.acceptsPreview(original: shared, resolved: url))
            #expect(!saved.matchesPost(url))
        }
    }

    @Test func ordinarySocialTitlesAreNeverEvidenceOfAPlace() {
        #expect(SocialReader.labelledTitle("Watch the full video now! TikTok · My Coffee Cafe").isEmpty)
        #expect(SocialReader.labelledTitle("Coffee by Emma on Instagram").isEmpty)
        #expect(SocialReader.labelledTitle("Cafe: Juniper Coffee, Portland") == "Cafe: Juniper Coffee, Portland")
    }

    @Test func onlyTheRequestedPlatformAndPostMayProvideThePreview() throws {
        let ref = try #require(SocialPostLink(short))
        let resolved = try #require(SocialPostLink(long))
        #expect(ref.acceptsPreview(original: short, resolved: long + "?tracking=123"))
        #expect(!ref.acceptsPreview(original: short, resolved: reel))
        #expect(!ref.acceptsPreview(original: reel, resolved: long))
        #expect(!ref.acceptsPreview(original: short, resolved: "https://www.tiktok.com/t/other"))
        #expect(!resolved.acceptsPreview(original: long, resolved: long + "4"))
        #expect(!resolved.acceptsPreview(original: long, resolved: "https://www.tiktok.com@wrong.example/p/123"))
        #expect(!resolved.acceptsPreview(original: long, resolved: "https://www.tiktok.com/login"))
        #expect(resolved.acceptsPreview(original: long, resolved: long))
    }

    @Test func aCreatorPrefixOnAnInstagramRedirectKeepsTheSamePostIdentity() throws {
        let clean = try #require(SocialPostLink(reel))
        let expanded = "https://www.instagram.com/coffee.host_7/reel/abcd/?igsh=private"
        #expect(SocialPostLink(expanded) == clean)
        #expect(clean.acceptsPreview(original: reel, resolved: expanded))
        #expect(!clean.acceptsPreview(original: reel, resolved: expanded.replacingOccurrences(of: "abcd", with: "Abcd")))
        #expect(!clean.acceptsPreview(original: reel, resolved: expanded.replacingOccurrences(of: "reel/", with: "p/")))
        #expect(SocialPostLink("https://instagram.com/coffee.host_7/p/a-b_C")?.url.absoluteString ==
            "https://www.instagram.com/p/a-b_C")
        let shared = try #require(SocialPostLink("https://www.instagram.com/share/reel/abcd"))
        #expect(shared.isShort && shared != clean)
        #expect(!clean.acceptsPreview(original: reel, resolved: shared.url.absoluteString))
        for name in ["..", ".", "bad.", "a..b", "a%2Fb", "accounts", "stories", "direct", "x/y",
                     String(repeating: "x", count: 31)] {
            #expect(SocialPostLink("https://instagram.com/\(name)/reel/abcd") == nil)
        }
    }

    @Test func noDetailsKeepsOneBookmarkAndAllowsLaterEnrichment() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        var ticket = SocialTicket(owner: "guest", source: short, findings: .init())
        ticket.requestPreview()
        #expect(ticket.action == .whenReady && ticket.media == .preview)
        var queued = try inbox.submitSocial(ticket)
        #expect(try inbox.submitSocial(ticket) == queued)
        #expect(queued.readyIDs(automatic: true).isEmpty)
        queued.finishPreview(.init())
        let saved = try inbox.replaceSocial(queued)
        #expect(saved.action == .linkOnly && saved.previewStatus == .noDetails)
        #expect(saved.media == nil && !saved.isFinished && saved.completed.isEmpty)
        let future = Date().addingTimeInterval(10 * 86_400)
        #expect(try inbox.socialReport(owner: "guest", now: future).tickets == [saved])
        var richer = SocialTicket(owner: "guest", source: short,
                                  findings: SocialReader.read(source: short, caption: SocialEvidenceTests.spice))
        richer.confirm(.selection)
        let accepted = try inbox.submitSocial(richer)
        #expect(accepted.id == richer.id)
        #expect(try inbox.socialReport(owner: "guest").tickets == [accepted])
    }

    @Test func linkFailureNeverClaimsASaveAndAnExplicitRetryCanRecover() throws {
        var ticket = SocialTicket(owner: "guest", source: reel, findings: .init())
        ticket.requestPreview()
        ticket.finishPreview(nil)
        #expect(ticket.previewStatus == .unavailable && ticket.action == .linkOnly && !ticket.isFinished)
        ticket.requestPreview()
        #expect(ticket.previewStatus == nil)
        let visible = SocialReader.read(source: reel, caption: SocialEvidenceTests.spice)
        ticket.finishPreview(visible)
        #expect(ticket.findings.recipes.count == 1 && ticket.previewStatus == .found)
        #expect(ticket.findings.incomplete && ticket.readyIDs(automatic: true).isEmpty)
        #expect(ticket.selectedIDs.isEmpty)
        ticket.requestPreview()
        #expect(ticket.media == nil && ticket.findings.recipes.count == 1)
    }

    @Test func aLinkCannotReplaceEditsOrBeCheckedWithoutAValidatedSource() {
        var ticket = SocialTicket(owner: "guest", source: "https://untrusted.invalid", findings: .init())
        ticket.requestPreview()
        #expect(ticket.media == nil && ticket.action == nil)
        ticket.media = .preview
        ticket.confirm(.whenReady)
        #expect(!ticket.valid)
        var edit = SocialTicket(owner: "guest", source: long, findings: .init(cafes: [SocialCafe(name: "My choice")]))
        edit.confirm(.review)
        edit.requestPreview()
        #expect(edit.media == nil && edit.action == .review && edit.findings.cafes.count == 1)
    }
}
#endif
