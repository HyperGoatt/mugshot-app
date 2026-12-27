#if DEBUG
import Foundation
import Testing
import UniformTypeIdentifiers
import UIKit
@testable import testMugshot

struct SocialShareTests {
    private let reel = "https://www.instagram.com/reel/Ab_7-d/?igsh=private#fragment"
    private let short = "https://www.tiktok.com/t/ZTY42/?share_id=private"
    private let caption = "Maple latte\n2 shots espresso\n15 ml maple syrup\nStir over ice."

    @Test func recognizedSourcesStripTrackingAndRefuseUnrelatedPages() {
        #expect(SocialPostLink(reel)?.url.absoluteString == "https://www.instagram.com/reel/Ab_7-d")
        #expect(SocialPostLink(short)?.isShort == true)
        #expect(SocialPostLink("https://vm.tiktok.com/Zabcde/")?.platform == .tiktok)
        #expect(SocialPostLink("https://vt.tiktok.com/Zabcde/")?.isShort == true)
        #expect(SocialPostLink("https://tiktok.com/@cup.1/photo/12345")?.isShort == false)
        #expect(SocialPostLink("https://www.instagram.com/share/reel/Abc7")?.isShort == true)
        #expect(SocialPostLink("https://m.instagram.com/p/Abc77/")?.platform == .instagram)
        for link in [
            "http://www.instagram.com/p/hi", "https://reader@instagram.com/p/hi",
            "https://instagram.com:8080/reel/abc", "https://tiktok.com/@cup",
            "https://instagram.com/accounts/login", "https://example.org/tiktok.com/t/Z",
            "https://subdomain.instagram.com/p/hi", "https://www.instagram.com/p/%2Fprivate",
            "https://instagram.com.example.org/reel/abc", "https://www.tiktok.com/t//invalid",
            "https://www.tiktok.com/@joe/video/NaN", "https://instagram.com/reel/abc/extra"
        ] { #expect(SocialPostLink(link) == nil) }
    }

    @MainActor @Test func readsWhatTheHostSuppliesAndKeepsOnlyASafeObservation() async throws {
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: caption)
        item.attachments = [
            NSItemProvider(object: try #require(NSURL(string: reel))),
            NSItemProvider(object: caption as NSString),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)
        ]
        let intake = await SocialShareInput.read([item])
        #expect(intake.link?.platform == .instagram)
        #expect(intake.caption == caption)
        #expect(intake.observation.attributed)
        #expect(intake.observation.plainText)
        #expect(intake.observation.url)
        #expect(intake.observation.imageCount == 2)
        #expect(intake.observation.movieCount == 1)
        #expect(intake.observation.textSize == .short)
        let encoded = String(decoding: try JSONEncoder().encode(intake.observation), as: UTF8.self)
        for sensitive in ["private","https","Maple","Ab_7","espresso","fragment"] {
            #expect(!encoded.contains(sensitive))
        }
    }

    @MainActor @Test func embeddedLinkAndURLOnlyAreDifferentFromCaptions() async throws {
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: short as NSString)]
        let bare = await SocialShareInput.read([item])
        #expect(bare.link?.platform == .tiktok)
        #expect(bare.observation.textSize == .none)
        #expect(bare.caption.isEmpty)
        item.attributedContentText = NSAttributedString(string: caption + "\n" + short)
        let withText = await SocialShareInput.read([item])
        #expect(withText.caption == caption)
        #expect(withText.observation.textSize == .short)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let ambiguous = await SocialShareInput.read([item])
        #expect(ambiguous.link == nil)
        #expect(ambiguous.observation.multipleLinks)
    }

    @MainActor @Test func readsAPreviewSuppliedByTheHostEvenWithoutAnImageAttachment() async throws {
        let item = NSExtensionItem()
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        provider.previewImageHandler = { finish, _, _ in finish?(image as NSData, nil) }
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.images.isEmpty && input.observation.imageCount == 0)
        let preview = try #require(await input.hostPreview())
        #expect(UIImage(data: preview) != nil)
        item.attributedContentText = NSAttributedString(string: short)
        let ambiguous = await SocialShareInput.read([item])
        #expect(await ambiguous.hostPreview() == nil)
    }

    @MainActor @Test func droppedSlidesAndMultipleFilmsCannotAppearComplete() async {
        let item = NSExtensionItem()
        let slides = (0..<11).map { _ in NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier) }
        item.attachments = Array(slides.prefix(10))
        let complete = await SocialShareInput.read([item])
        #expect(!complete.observation.incomplete)
        item.attachments = slides
        let overLimit = await SocialShareInput.read([item])
        #expect(overLimit.observation.imageCount == 11)
        #expect(overLimit.observation.incomplete)
        item.attachments = (0..<2).map { _ in NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier) }
        let twoMovies = await SocialShareInput.read([item])
        #expect(twoMovies.observation.movieCount == 2)
        #expect(twoMovies.observation.incomplete)
    }

    @MainActor @Test func slideLoadingIsBoundedEvenIfAHostNeverResponds() async throws {
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, fileOptions: [], visibility: .all) { _ in nil }
        let start = ProcessInfo.processInfo.systemUptime
        let stalled = await SocialShareInput.image(provider, until: start + 0.05)
        #expect(stalled == nil)
        #expect(ProcessInfo.processInfo.systemUptime - start < 1)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        let available = NSItemProvider(object: image)
        let bytes = await SocialShareInput.image(available, until: ProcessInfo.processInfo.systemUptime + 2)
        #expect(UIImage(data: try #require(bytes)) != nil)
        let expired = await SocialShareInput.image(available, until: start)
        #expect(expired == nil)
    }

    @MainActor @Test func aProviderThatNeverReturnsCannotBlockTheSheet() async {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { _ in nil }
        let item = NSExtensionItem()
        item.attachments = [provider]
        let intake = await SocialShareInput.read([item], timeout: 0.05)
        #expect(intake.observation.incomplete)
        #expect(intake.caption.isEmpty)
    }

    @MainActor @Test func aMissingURLDoesNotTurnASiblingIntoAStandalonePlace() async throws {
        let note = "Personal note for next week"
        let text = NSItemProvider(object: note as NSString)
        let missing = NSItemProvider()
        missing.suggestedName = "Private document"
        missing.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let picture = NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier)
        let item = NSExtensionItem()
        for attachments in [[text, missing], [missing, text, picture]] {
            item.attachments = attachments
            item.attributedTitle = NSAttributedString(string: "Private title")
            let input = await SocialShareInput.read([item])
            #expect(input.observation.incomplete && input.observation.urlOffered && !input.observation.url)
            #expect(input.needsURLRetry)
            #expect(input.link == nil && input.firstURL == nil)
            #expect(input.texts.isEmpty && input.caption.isEmpty && input.title.isEmpty)
            #expect(input.images.isEmpty && input.suggestedName == nil)
            #expect(input.observation.imageCount == attachments.count - 2)
        }
        let stalled = NSItemProvider()
        stalled.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { _ in nil }
        item.attributedContentText = NSAttributedString(string: note)
        item.attachments = [stalled]
        let timeout = await SocialShareInput.read([item], timeout: 0.05)
        #expect(timeout.needsURLRetry && timeout.observation.incomplete && timeout.texts.isEmpty && timeout.caption.isEmpty)

        item.attributedTitle = nil
        item.attributedContentText = nil
        item.attachments = [text]
        let standalone = await SocialShareInput.read([item])
        #expect(!standalone.needsURLRetry && standalone.texts == [note] && standalone.caption == note)
        item.attachments = [picture]
        let screenshot = await SocialShareInput.read([item])
        #expect(!screenshot.needsURLRetry && screenshot.images.count == 1)
        let place = try #require(NSURL(string: "https://maps.apple.com/?q=Corner"))
        item.attachments = [NSItemProvider(object: place), text]
        let resolved = await SocialShareInput.read([item])
        #expect(!resolved.needsURLRetry && resolved.firstURL == place as URL && resolved.texts.contains(note))
    }

    @MainActor @Test func aCancelledShareCannotLeaveStandaloneInputsForSearch() async {
        let task = Task { @MainActor in
            let item = NSExtensionItem()
            item.attributedContentText = NSAttributedString(string: "Personal note")
            item.attachments = [NSItemProvider(object: "Any text" as NSString)]
            return await SocialShareInput.read([item])
        }
        task.cancel()
        let input = await task.value
        #expect(input.texts.isEmpty && input.caption.isEmpty && input.images.isEmpty)
    }

    @MainActor @Test func aShareCanEnrichTheHostsPartialCaptionWithoutPersistingIt() async throws {
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: "📍 Elm Coffee, North Bay\n" + short)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: short)))]
        let input = await SocialShareInput.read([item])
        let fresh = try #require(input.freshPost())
        #expect(fresh.link == SocialPostLink(short))
        #expect(fresh.host?.caption == "📍 Elm Coffee, North Bay")
        #expect(fresh.host?.incomplete == false && fresh.host?.evidence.isEmpty == true)
        let report = String(decoding: try JSONEncoder().encode(input.observation), as: UTF8.self)
        #expect(!report.contains("Elm") && !report.contains("private"))
        #expect(SocialShareInput.pasted(short).freshPost() == nil)
    }

    @MainActor @Test func onlyAnOptionalTextFailureOnTheVerifiedURLProviderCanBeIgnored() async throws {
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: caption)
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.observation.incomplete)
        let fresh = try #require(input.freshPost())
        #expect(fresh.link == SocialPostLink(reel))
        #expect(fresh.host?.caption == caption && fresh.host?.incomplete == true)

        let missing = NSItemProvider()
        missing.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        item.attachments = [provider, missing]
        let unresolved = await SocialShareInput.read([item])
        #expect(unresolved.freshPost() == nil)
    }

    @MainActor @Test func aTextlessThumbnailOnTheVerifiedURLCannotPreventReadingThatPost() async throws {
        let item = NSExtensionItem()
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.images.count == 1)
        // An existing review can be retried before OCR. A failed thumbnail
        // read adds no evidence to the first share either.
        #expect(input.freshPost()?.link == SocialPostLink(reel))
        let fresh = try #require(input.freshPost(incomplete: true))
        #expect(fresh.link == SocialPostLink(reel) && fresh.host == nil)

        item.attributedContentText = NSAttributedString(string: caption)
        let withText = await SocialShareInput.read([item])
        #expect(withText.freshPost()?.host?.incomplete == true)
        let host = try #require(withText.freshPost(incomplete: true)?.host)
        #expect(host.caption == caption && host.incomplete && host.evidence.isEmpty)
        let thumbnail = SocialEvidence(kind: .slide, position: 1, text: "Sift the cocoa.")
        #expect(withText.freshPost(evidence: [thumbnail])?.host?.evidence.count == 1)
        #expect(withText.freshPost(evidence: [thumbnail, thumbnail]) == nil)

        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let textOnly = await SocialShareInput.read([item])
        #expect(textOnly.freshPost(evidence: [thumbnail]) == nil)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel))),
                            NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)]
        let otherProvider = await SocialShareInput.read([item])
        #expect(otherProvider.freshPost(evidence: [thumbnail]) == nil)
        item.attachments = [provider, NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)]
        let independentImage = await SocialShareInput.read([item])
        #expect(independentImage.freshPost(incomplete: true) == nil)
    }

    @MainActor @Test func aRepeatWarningRequiresAnExactPostPathFromEveryRepresentation() async throws {
        let item = NSExtensionItem()
        let warning = "External use only\nSong: Harbor Lantern Cafe"
        item.attributedContentText = NSAttributedString(string: warning)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let exact = await SocialShareInput.read([item])
        #expect(exact.freshPost(forRepeat: true)?.host?.caption == warning)
        let other = "https://www.instagram.com/another/reel/Ab_7-d/"
        item.attributedContentText = NSAttributedString(string: warning + "\n" + other)
        let mixed = await SocialShareInput.read([item])
        #expect(mixed.freshPost()?.link == SocialPostLink(reel))
        #expect(mixed.freshPost(forRepeat: true) == nil)
        item.attributedContentText = NSAttributedString(string: warning)
        item.attributedTitle = NSAttributedString(string: other)
        let attributed = await SocialShareInput.read([item])
        #expect(attributed.freshPost(forRepeat: true) == nil)
        item.attributedTitle = nil
        item.attributedContentText = nil
        item.attachments = [NSItemProvider(object: (warning + "\n" + other) as NSString)]
        let named = await SocialShareInput.read([item])
        #expect(named.freshPost()?.link == SocialPostLink(reel))
        #expect(named.freshPost(forRepeat: true) == nil)
        item.attachments = [NSItemProvider(object: (warning + "\n" + short) as NSString)]
        let embedded = await SocialShareInput.read([item])
        #expect(embedded.freshPost(forRepeat: true)?.host?.caption == warning)
    }

    @MainActor @Test func plainTextMustBelongToTheSharedPostBeforeItCanSupplyEvidence() async throws {
        let item = NSExtensionItem()
        let unrelated = "📍 River Coffee | Lake Town"
        let note = NSItemProvider(object: unrelated as NSString)
        let url = NSItemProvider(object: try #require(NSURL(string: reel)))
        for providers in [[note, url], [url, note]] {
            item.attachments = providers
            let input = await SocialShareInput.read([item])
            let fresh = try #require(input.freshPost())
            #expect(fresh.link == SocialPostLink(reel) && fresh.host == nil)
            #expect(input.caption.isEmpty)
        }

        // The item caption, a representation of the URL itself, and text
        // containing the same post are all still useful for this share.
        item.attributedContentText = NSAttributedString(string: caption)
        let attributed = await SocialShareInput.read([item])
        #expect(attributed.freshPost()?.host?.caption == caption)
        item.attributedContentText = nil
        let embedded = NSItemProvider(object: (caption + "\n" + reel) as NSString)
        item.attachments = [note, embedded]
        let inText = await SocialShareInput.read([item])
        #expect(inText.freshPost()?.host?.caption == caption)
        let bytes = Data(caption.utf8)
        url.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(bytes, nil)
            return nil
        }
        item.attachments = [note, url]
        let sameProvider = await SocialShareInput.read([item])
        #expect(sameProvider.freshPost()?.host?.caption == caption)
        item.attachments = [note]
        let standalone = await SocialShareInput.read([item])
        #expect(standalone.link == nil && standalone.caption == unrelated)
    }

    @MainActor @Test func aSecondOrUnresolvedAttachmentCannotAuthorizeAPublicRead() async throws {
        let source = NSItemProvider(object: try #require(NSURL(string: short)))
        let missing = NSItemProvider()
        missing.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let item = NSExtensionItem()
        for other in [missing, NSItemProvider(object: try #require(NSURL(string: reel))),
                      NSItemProvider(object: try #require(NSURL(string: "https://example.org/other"))),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.pdf.identifier),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)] {
            item.attachments = [source, other]
            let input = await SocialShareInput.read([item], timeout: 0.35)
            #expect(input.freshPost() == nil)
        }
        item.attachments = [source]
        item.attributedContentText = NSAttributedString(string: "More at https://example.org")
        let secondAddress = await SocialShareInput.read([item])
        #expect(secondAddress.freshPost() == nil)
        item.attributedContentText = NSAttributedString(string: String(repeating: "x", count: 8193))
        let tooMuch = await SocialShareInput.read([item])
        #expect(tooMuch.freshPost() == nil)
    }

    @MainActor @Test func anUnrelatedShareItemCannotSupplyPostMediaOrATitle() async throws {
        let note = NSExtensionItem()
        note.attributedTitle = NSAttributedString(string: "Cafe: Harbor, West Bay")
        note.attributedContentText = NSAttributedString(string: caption)
        let photo = NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)
        let movie = NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)
        note.attachments = [photo, movie]
        let target = NSExtensionItem()
        let url = NSItemProvider(object: try #require(NSURL(string: reel)))
        target.attachments = [url]
        for items in [[target, note], [note, target]] {
            let value = await SocialShareInput.read(items)
            #expect(value.link == SocialPostLink(reel))
            #expect(value.caption.isEmpty && value.title.isEmpty)
            #expect(value.images.isEmpty && value.movies.isEmpty)
            #expect(value.observation.imageCount == 1 && value.observation.movieCount == 1)
            #expect(value.observation.incomplete && value.freshPost() == nil)
        }
        for other in [photo, movie] {
            target.attachments = [other, url]
            let value = await SocialShareInput.read([target])
            #expect(value.images.isEmpty && value.movies.isEmpty)
            #expect(value.observation.incomplete && value.freshPost() == nil)
        }
        let second = NSExtensionItem()
        second.attachments = [photo]
        note.attachments = [photo]
        let album = await SocialShareInput.read([note, second])
        #expect(album.link == nil && album.images.count == 2 && album.caption == caption)
    }

    @MainActor @Test func aHostTitleMustReferToTheSameSharedPost() async throws {
        let item = NSExtensionItem()
        let title = "Cafe: Juniper, North Bay"
        item.attributedTitle = NSAttributedString(string: title)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: short)))]
        let input = await SocialShareInput.read([item])
        let titleText = SocialEvidence(kind: .slide, position: 0, text: title)
        #expect(input.freshPost(evidence: [titleText])?.host?.evidence.first?.text == title)
        let unrelated = SocialEvidence(kind: .slide, position: 0, text: "Cafe: Another, South Bay")
        #expect(input.freshPost(evidence: [unrelated]) == nil)
        item.attributedTitle = NSAttributedString(string: title + "\n" + short)
        let repeated = await SocialShareInput.read([item])
        #expect(repeated.title == title)
        #expect(repeated.freshPost(evidence: [titleText])?.host?.evidence.first?.text == title)
        item.attributedTitle = NSAttributedString(string: title + " " + reel)
        let mixed = await SocialShareInput.read([item])
        #expect(mixed.title.isEmpty && mixed.freshPost() == nil)
    }

    @Test func finishTheCheckRestoresNormalSharingAndRetainsOnlyTemporaryCounts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SocialShareCheck(root: root)
        let now = Date()
        try store.configure(["--check-social-shares"], now: now)
        let current = try #require(store.active(at: now))
        var entry = SocialShareCheck.Record(observation: .init(platform: .instagram, url: true))
        entry.origin = .instagram
        entry.example = .caption
        try store.record(entry, id: UUID(), session: current, now: now)
        try store.finish(current)
        #expect(store.active(at: now) == nil)
        #expect(throws: RecipeImportError.self) { try store.record(entry, id: UUID(), session: current, now: now) }
        let report = try #require(try store.summary(at: now))
        #expect(report.session.id == current.id)
        #expect(report.entries == 1 && report.linkOnly == 1)
        #expect(report.active == false && report.nativeCount == (entry.simulator ? 0 : 1))
        try store.configure([], now: now.addingTimeInterval(86_400))
        #expect(try store.summary(at: now.addingTimeInterval(86_400)) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func temporaryCheckRequiresOptInAndRejectsLateOrRepeatedCallbacks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SocialShareCheck(root: root)
        let start = Date()
        try store.configure([], now: start)
        #expect(store.active(at: start) == nil)
        try store.configure(["--check-social-shares"], now: start)
        let session = try #require(store.active(at: start))
        let example = SocialShareCheck.Record(observation: .init(platform: .tiktok, url: true))
        let id = UUID()
        let folder = root.appendingPathComponent(session.id.uuidString)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try store.record(example, id: id, session: session, now: start)
        try store.record(example, id: id, session: session, now: start)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files == [id.uuidString + ".json"])
        let data = try Data(contentsOf: folder.appendingPathComponent(files[0]))
        let contents = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(contents["simulator"] as? Bool == example.simulator)
        #expect(Set(contents.keys) == ["simulator", "record"])
        #expect(store.active(at: start.addingTimeInterval(1800)) == nil)
        #expect(store.active(at: start.addingTimeInterval(-100)) == nil)
        #expect(throws: RecipeImportError.self) {
            try store.record(example, id: UUID(), session: session, now: start.addingTimeInterval(1801))
        }
        try store.configure(["--check-social-shares"], now: start)
        #expect(throws: RecipeImportError.self) { try store.record(example, id: UUID(), session: session, now: start) }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try store.configure(["--end-share-check"], now: start)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        try store.configure(["--check-social-shares"], now: start)
        try store.configure([], now: start.addingTimeInterval(86_400))
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
#endif
