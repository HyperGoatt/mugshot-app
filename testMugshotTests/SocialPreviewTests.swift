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
