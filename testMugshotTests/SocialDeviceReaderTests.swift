#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialDeviceReaderTests {
    private let source = "https://www.tiktok.com/t/FirstPost"
    private let post = "https://www.tiktok.com/@baker/video/742"
    private let reel = "https://www.instagram.com/reels/AnotherReel"

    #if MUGSHOT_ON_DEVICE_POSTS
    @Test func aNewShareCanStartOnThePhoneWithoutPairingOrARegisteredLink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        #expect(inbox.reader(owner: "guest") == nil)
        for url in [source, post, reel] {
            let ticket = SocialTicket(owner: "guest", source: url, findings: .init())
            #expect(SocialPostRequest(ticket, inbox: inbox) == nil)
            #expect(SocialPostRequest(ticket, inbox: inbox, directShare: true) != nil)
        }
    }
    #endif

    private let movie = "https://v13-webapp-prime.us.tiktok.com/video/part?expires=123"
    private let igMovie = "https://scontent-east1-2.cdninstagram.com/o1/movie.mp4"
    private let text = "Orchard Latte. Ingredients: - 100 ml milk - 1 tsp honey 1. Steam the milk. 2. Stir in honey."
    private typealias Fields = [String: Any]

    private func page(_ payload: Fields, tiktok: Bool = true) throws -> Data {
        let raw = try JSONSerialization.data(withJSONObject: payload)
        let id = tiktok ? "__UNIVERSAL_DATA_FOR_REHYDRATION__" : "data"
        let inline = String(decoding: raw, as: UTF8.self)
        return Data("<html><script type=\"application/json\" id=\"\(id)\">\(inline)</script></html>".utf8)
    }

    private func tiktok(_ changes: Fields = [:], status: Int = 0) throws -> SocialPublicPost {
        let video: Fields = ["duration": 30, "bitrateInfo": [
            ["CodecType": "h264", "PlayAddr": ["DataSize": "9000", "UrlList": [movie]]]
        ]]
        var item: Fields = [
            "author": ["uniqueId": "baker", "privateAccount": false], "id": "742",
            "privateItem": false, "secret": false, "video": video, "desc": text
        ]
        item.merge(changes, uniquingKeysWith: { _, new in new })
        let detail: Fields = ["statusCode": status, "itemInfo": ["itemStruct": item]]
        let data = try page(["__DEFAULT_SCOPE__": ["webapp.video-detail": detail]])
        return try SocialPublicPost.parse(data, for: #require(SocialPostLink(post)), requested: #require(SocialPostLink(source)))
    }

    private func instagram(_ changes: Fields = [:], gated: Bool = false) throws -> SocialPublicPost {
        var item: Fields = [
            "code": "AnotherReel", "media_type": 2, "product_type": "clips",
            "user": ["username": "orchestra", "is_private": false],
            "caption": ["text": text], "video_versions": [["url": igMovie]]
        ]
        item.merge(changes, uniquingKeysWith: { _, new in new })
        var media: Fields = ["code": "AnotherReel", "if_not_gated_logged_out": item]
        if gated { media["gating_ruling"] = ["message": "Unavailable"] }
        let result: Fields = ["__bbox": ["result": ["data": ["xig_polaris_media": media]]]]
        let entry: [Any] = ["RelayPrefetchedStreamCache", [], "", ["key", result]]
        let block: Fields = ["__bbox": ["require": [entry]]]
        let data = try page(["require": [["root", [], "", [block]]]], tiktok: false)
        let link = try #require(SocialPostLink(reel))
        return try SocialPublicPost.parse(data, for: link, requested: link)
    }

    @Test func directVideoChecksRequireThePostCreatorAndPublicVisibility() throws {
        let clip = try tiktok()
        #expect(clip.caption == text && clip.movie?.absoluteString == movie && clip.credit.handle == "@baker")
        #expect(clip.credit.canonical == post)
        let film = try instagram()
        #expect(film.caption == text && film.movie?.absoluteString == igMovie && film.credit.handle == "@orchestra")
        #expect(film.credit.canonical.hasSuffix("/reel/AnotherReel"))
        #expect(throws: RecipeImportError.self) { try tiktok(status: 10216) }
        #expect(throws: RecipeImportError.self) { try instagram(gated: true) }
        let blocked: [Fields] = [
            ["id": "741"], ["secret": true], ["privateItem": true], ["privateItem": 0],
            ["forFriend": true], ["imagePost": [:]], ["isContentClassified": true],
            ["author": ["uniqueId": "another", "privateAccount": false]],
            ["author": ["uniqueId": "baker", "privateAccount": true]], ["author": ["uniqueId": "baker"]]
        ]
        for item in blocked { #expect(throws: RecipeImportError.self) { try tiktok(item) } }
        let invalid: [Fields] = [
            ["user": ["username": "artist", "is_private": true]], ["media_type": 1],
            ["user": ["username": "accounts", "is_private": false]], ["code": "anotherreel"],
            ["user": ["username": "artist", "is_private": false, "is_unpublished": true]],
            ["product_type": "carousel"], ["user": ["username": "artist"]]
        ]
        for item in invalid { #expect(throws: RecipeImportError.self) { try instagram(item) } }
    }

    @Test func onlyASingleSamePlatformRedirectCanExpandAShortLink() throws {
        let tiny = try #require(SocialPostLink(source))
        let direct = try #require(SocialPostLink(post))
        let result = try SocialPublicPost.destination(post + "/?tracking=discard", for: tiny)
        #expect(result == direct)
        let shortReel = try #require(SocialPostLink("https://www.instagram.com/share/reel/Fresh"))
        #expect(try SocialPublicPost.destination(reel, for: shortReel).identity.hasSuffix("/reel/AnotherReel"))
        for bad in [source, reel, "http://www.tiktok.com/@baker/video/742", "https://www.tiktok.com/@baker/photo/742",
                    "https://www.tiktok.com:443/@baker/video/742", "https://www.tiktok.com.evil.test/@baker/video/742",
                    "https://www.instagram.com/share/p/photo", "https://127.0.0.1/video"] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(bad, for: tiny) }
        }
        #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(post, for: direct) }
    }

    @Test func anAddressInACaptionIsNeverUsedAsMedia() throws {
        for bad in ["https://127.0.0.1/a", "file:///tmp/file", "http://v16.tiktok.com/video",
                    "https://v16.tiktok.com.evil.test/file", "https://www.tiktok.com/video", "https://user@v16.tiktok.com/file",
                    "https://v16.tiktok.com:8080/x", "https://v16.tiktok.com%2eexample.com/x", "https://v16.tiktok.com/a#frag",
                    "https://v16.tiktok.com\\@evil.test/movie", "https://scontent-x.cdninstagram.com.evil.test/a"] {
            for platform in SocialPostLink.Platform.allCases {
                #expect(SocialPublicPost.movieURL(bad, for: platform) == nil)
            }
        }
        #expect(SocialPublicPost.movieURL(movie, for: .instagram) == nil)
        #expect(SocialPublicPost.movieURL(igMovie, for: .tiktok) == nil)
        let oversized = try tiktok(["video": ["duration": 121, "playAddr": movie]])
        #expect(oversized.movie == nil && oversized.caption == text)
        let noFile = try instagram(["caption": ["text": "try " + igMovie], "video_versions": []])
        #expect(noFile.movie == nil && noFile.caption.contains(igMovie))
        let link = try #require(SocialPostLink(reel))
        let oversizedHTML = Data(repeating: 32, count: SocialPublicPost.pageLimit + 1)
        for doc in [oversizedHTML, Data("<script>alert('cafe')</script>".utf8), Data("login".utf8)] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.parse(doc, for: link, requested: link) }
        }
    }

    @Test func transportRefusesRedirectsAndOversizedOrUnexpectedResponses() throws {
        let url = try #require(URL(string: movie))
        func response(_ status: Int, _ type: String, _ length: Int) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                        headerFields: ["Content-Type": type, "Content-Length": String(length)]))
        }
        let video = try response(200, "video/mp4", 81_000)
        let login = try response(302, "text/html", 32)
        #expect(SocialPostHTTP.Part.movie.allows(video))
        #expect(!SocialPostHTTP.Part.movie.allows(login))
        #expect(SocialPostHTTP.Part.redirect.allows(login))
        #expect(!SocialPostHTTP.Part.page.allows(video))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(200, "video/mp4", SocialFiles.movieLimit + 1)))
        #expect(try !SocialPostHTTP.Part.page.allows(response(200, "text/html", SocialPublicPost.pageLimit + 1)))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(403, "video/mp4", 80)))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(200, "application/vnd.apple.mpegurl", 80)))
    }

    @Test func aDownloadMustBeAnMP4EvenWhenAnAllowedServerClaimsToSendOne() throws {
        let header = Data([0, 0, 0, 24]) + Data("ftypisom".utf8)
        #expect(SocialPostHTTP.isMovie(header))
        for invalid in [Data(), header.prefix(7), Data("#EXTM3U\nhttps://example.com/file".utf8),
                        Data("<html>Log in to continue".utf8), Data([0, 0, 0, 2]) + Data("ftypisom".utf8)] {
            #expect(!SocialPostHTTP.isMovie(invalid))
        }
        let video: Fields = ["duration": 12, "playAddr": movie, "bitrateInfo": [
            ["CodecType": "h264", "PlayAddr": ["DataSize": "999999999", "UrlList": [movie]]]
        ]]
        #expect(try tiktok(["video": video]).movie == nil)
    }

    @Test func onlyANewShareOrAnExplicitlyDeferredCheckCanUseTheDevice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        let owner = "user." + UUID().uuidString
        try inbox.activate(owner)
        let permit = SocialPostReader.Post(source: source, canonical: post, key: Data(repeating: 7, count: 32))
        let paired = SocialPostReader(session: UUID(), expires: Date.now.timeIntervalSince1970 + 90, posts: [permit])
        let id = UUID()
        try JSONEncoder().encode(paired).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: owner, from: root)
        var ticket = SocialTicket(owner: owner, source: source, findings: .init())
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: false)?.onDevice == false)
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        let first = try #require(SocialPostRequest(ticket, inbox: inbox, directShare: true, allowDevice: true))
        #expect(first.onDevice && first.sharedSession == nil)
        ticket.requestPreview()
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        ticket.readOnDevice = true
        #expect(ticket.valid)
        let queued = try inbox.submitSocial(ticket)
        let saved = try #require(try inbox.socialReport(owner: owner).tickets.first)
        #expect(saved == queued)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true)?.onDevice == true)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: false) == nil)
        let exported = try #require(try inbox.socialExport(owner: owner).tickets.first)
        #expect(exported.source == source && exported.readOnDevice == nil && exported.sharedReadSession == nil)
        #expect(try inbox.socialReport(owner: owner).tickets == [saved])
        ticket.sharedReadSession = paired.session
        #expect(!ticket.valid)
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        try inbox.activate(owner, sharesEnabled: false)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true) == nil)
        try inbox.activate("guest")
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true) == nil)
        var retry = saved
        retry.finishPreview(nil)
        #expect(retry.media == nil && retry.readOnDevice == nil && retry.action == .linkOnly)
        #expect(retry.canCheckLink && retry.source == source && retry.valid)
    }

    private let syrup = """
    Recipe for Orchard Syrup:
    - 1 cup water
    - 1 cup sugar
    Simmer and let cool to the side
    - 1 tsp pear extract
    - 2 tsp orange blossom water
    """

    @Test func speechCompletesOnlyTheUnchangedMeasurementsAfterAnEarlyConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": syrup])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 1, text: "Let it cool before you add one teaspoon of"),
                             .init(kind: .speech, position: 3, text: "pear extract and two teaspoons of orange blossom water.")],
                  framesDecoded: 7)
        })
        let link = try #require(SocialPostLink(source))
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(first.stage == .caption)
        var ticket = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let recipe = try #require(ticket.captionForConfirmation)
        ticket.confirmCaption(recipe.id, checking: recipe)
        ticket.readOnDevice = true
        ticket.minimize()
        #expect(ticket.valid && ticket.checkingConfirmedRecipe && ticket.readyIDs(automatic: true).isEmpty)
        var resumed = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
        #expect(SocialPostRequest(resumed, inbox: inbox, allowDevice: true)?.onDevice == true)
        let last = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(last.stage == .video)
        resumed.finishConfirmedVideo(last)
        resumed.finishConfirmedVideo(last)
        #expect(resumed.findings.recipes.first?.drink.steps == ["Simmer and let cool to the side",
                                                               "Once cool, add pear extract and orange blossom water."])
        #expect(resumed.readyIDs(automatic: true) == [recipe.id])
        #expect(resumed.valid && !resumed.checkingConfirmedRecipe && resumed.readOnDevice == nil)
        var altered = last.findings
        altered.recipes[0].drink.items[0].amount = 99
        ticket.finishConfirmedVideo(.init(findings: altered, stage: .frames))
        #expect(ticket.valid && ticket.action == .review && ticket.readOnDevice == nil)
        #expect(ticket.findings.recipes.first?.drink.items.first?.amount != 99)
    }

    @Test func aCaptionIsNotAVideoAndFailedReadsStillRequireConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": syrup])
        let link = try #require(SocialPostLink(source))
        let denied = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.badServerResponse) })
        let written = try await denied.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(written.stage == .captionOnly && written.findings.recipes.count == 1)
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
        ticket.requestPreview()
        ticket.readOnDevice = true
        ticket.finishPost(written.findings)
        ticket.minimize()
        #expect(ticket.valid && ticket.captionForConfirmation != nil && ticket.readyIDs(automatic: true).isEmpty)
        #expect(ticket.readOnDevice == nil && ticket.media == nil)
        let silent = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 9, speechUnavailable: true) })
        let checked = try await silent.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(checked.stage == .frames && checked.findings.credit == clip.credit)
        let invalid = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 0) })
        let fallback = try await invalid.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(fallback.stage == .captionOnly)
        let unknown = try tiktok(["desc": "Just singing."])
        let offline = SocialDeviceReader(load: { _ in unknown }, inspect: { _ in throw URLError(.timedOut) })
        await #expect(throws: URLError.self) {
            try await offline.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test func accountChangesAndCancellationCannotReturnStaleResults() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        let other = "user." + UUID().uuidString
        let clip = try tiktok(["desc": syrup])
        let link = try #require(SocialPostLink(source))
        try inbox.activate("guest")
        let loading = SocialDeviceReader(load: { _ in try inbox.activate(other); return clip }, inspect: { _ in
            Issue.record("A stale account started a movie")
            return .init()
        })
        await #expect(throws: RecipeImportError.self) {
            try await loading.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        }
        try inbox.activate("guest")
        let processing = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            try inbox.activate(other)
            return .init(framesDecoded: 3)
        })
        await #expect(throws: RecipeImportError.self) {
            try await processing.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        try inbox.activate("guest")
        let cancelled = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) {
            try await cancelled.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        #expect(try inbox.socialReport(owner: "guest").tickets.isEmpty)
    }
}
#endif
